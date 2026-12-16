# frozen_string_literal: true

# rubocop:disable Lint/ConstantDefinitionInBlock

# Property-based tests. Each property states an invariant that must hold for
# *every* configuration or input the generators can produce; PropCheck shrinks
# any counterexample to a minimal one and prints it.

require "active_record"
require "prop_check"
require "timeout"

RSpec.describe "CoolId properties" do
  G = PropCheck::Generators

  before(:each) { CoolId.reset_configuration }
  after(:each) { CoolId.reset_configuration }

  def fake_model(name = "FakeModel")
    Class.new do
      define_singleton_method(:name) { name }
      define_singleton_method(:exists?) { |**| false }
      define_singleton_method(:primary_key) { "id" }
      define_singleton_method(:cool_id_config) { nil }
    end
  end

  def pick(*values)
    G.one_of(*values.map { |v| G.constant(v) })
  end

  def string_from(chars, min:, max:)
    G.array(pick(*chars), min: min, max: max).map(&:join)
  end

  let(:separator_gen) { pick("_", "-", ".", " ", "a", "", "__", "_-", "_a_", "_ab", "a-a") }
  let(:alphabet_gen) { string_from(("a".."f").to_a + %w[0 1 _ - A], min: 0, max: 8) }
  let(:prefix_gen) { string_from(%w[u s r a b _ -], min: 1, max: 5) }
  let(:length_gen) { G.choose(-1..16) }

  # The documented preconditions for a usable configuration. A configuration that meets
  # them must generate ids; one that does not must be rejected with ArgumentError.
  def usable_config?(separator:, alphabet:, length:)
    !separator.empty? &&
      alphabet.chars.uniq.length >= 2 &&
      unambiguous?(alphabet, separator) &&
      length >= 1
  end

  # Tries every key that could hide a later occurrence of the separator. Only separator characters
  # can take part in one, and a key as long as the separator is long enough to hold all of it.
  def unambiguous?(alphabet, separator)
    chars = alphabet.chars & separator.chars
    (1..separator.length).all? do |length|
      chars.repeated_permutation(length).all? do |key|
        "#{separator}#{key.join}".rindex(separator).zero?
      end
    end
  end

  describe "generate/parse round trip" do
    it "accepts exactly the usable configurations and every generated id parses back to its config" do
      PropCheck
        .forall(
          separator: separator_gen,
          alphabet: alphabet_gen,
          prefix: prefix_gen,
          length: length_gen,
          global_alphabet: G.boolean,
          separator_set_after_config: G.boolean
        ) do |separator:, alphabet:, prefix:, length:, global_alphabet:, separator_set_after_config:|
          CoolId.reset_configuration
          model = fake_model
          registry = CoolId::Registry.new
          # A per-model alphabet is also checked against the separator in effect when the model is declared.
          declaration_separator = separator_set_after_config ? CoolId::DEFAULT_SEPARATOR : separator
          usable = usable_config?(separator: separator, alphabet: alphabet, length: length) &&
            (global_alphabet || unambiguous?(alphabet, declaration_separator))

          begin
            CoolId.separator = separator unless separator_set_after_config
            config = if global_alphabet
              CoolId.alphabet = alphabet
              CoolId.length = length
              CoolId::Config.new(prefix: prefix, model_class: model)
            else
              CoolId::Config.new(prefix: prefix, alphabet: alphabet, length: length, model_class: model)
            end

            CoolId.separator = separator if separator_set_after_config
            registry.register(prefix, model)
            id = Timeout.timeout(2) { CoolId.generate_id(config) }
          rescue ArgumentError => e
            expect(usable).to(be(false), "usable configuration rejected: #{e.message}")
            next
          end

          expect(usable).to(be(true), "unusable configuration accepted, generated #{id.inspect}")
          parsed = registry.parse(id)
          expect(parsed).not_to(be_nil, "generated #{id.inspect} but it does not parse")
          expect(parsed.prefix).to(eq(prefix))
          expect(parsed.key.length).to(eq(length))
          expect(parsed.key.chars - alphabet.chars).to(be_empty)
          expect(id).to(eq("#{prefix}#{separator}#{parsed.key}"))
        end
    end
  end

  describe "parse totality" do
    it "never raises on a string and reassembles any id it returns" do
      registry = CoolId::Registry.new
      %w[usr a a_b _ x-y].each { |prefix| registry.register(prefix, fake_model(prefix)) }
      id_chars = %w[u s r a b x y _ - . 1] + ["", " ", "é", "\n", "\xFF"]

      PropCheck
        .forall(
          separator: pick("_", "__", " ", "_x_"),
          id: G.one_of(string_from(id_chars, min: 0, max: 12), G.printable_string, G.string)
        )
        .with_config(n_runs: 1000) do |separator:, id:|
          CoolId.separator = separator
          parsed = registry.parse(id)
          next if parsed.nil?

          expect(parsed.id).to(eq(id))
          expect(parsed.key).not_to(be_empty)
          expect("#{parsed.prefix}#{CoolId.separator}#{parsed.key}").to(eq(id))
        end
    end
  end

  describe "uniqueness under collision pressure" do
    before(:all) do
      ActiveRecord::Base.establish_connection(adapter: "sqlite3", database: ":memory:")
      ActiveRecord::Base.connection.create_table(:pk_items, id: :string) do |t|
        t.string(:name)
      end

      ActiveRecord::Base.connection.create_table(:field_items) do |t|
        t.string(:public_id)
        t.string(:name)
      end
    end

    after(:all) do
      ActiveRecord::Base.connection.drop_table(:pk_items)
      ActiveRecord::Base.connection.drop_table(:field_items)
      ActiveRecord::Base.connection.close
    end

    class PkItem < ActiveRecord::Base
      include CoolId::Model
      cool_id prefix: "pki"
    end

    class FieldItem < ActiveRecord::Base
      include CoolId::Model
      cool_id prefix: "fli", id_field: :public_id
    end

    # The id space is at most 9 ids. Filling the last free slot takes a random draw with
    # probability >= 1/9 per attempt, so 1000 attempts fail with probability (8/9)**1000 ~ 1e-52:
    # giving up before the space is full is a bug, not bad luck.
    it "never stores a duplicate id and only gives up once the id space is exhausted" do
      PropCheck
        .forall(
          model: pick(PkItem, FieldItem),
          alphabet: pick("ab", "abc", "xy"),
          length: pick(1, 2)
        )
        .with_config(n_runs: 20) do |model:, alphabet:, length:|
          model.delete_all
          field = (model == FieldItem) ? :public_id : :id
          model.cool_id(
            prefix: model.cool_id_config.prefix,
            alphabet: alphabet,
            length: length,
            max_retries: 1000,
            id_field: model.cool_id_config.id_field
          )
          space = alphabet.length ** length

          created = 0
          gave_up = false
          (space + 1).times do
            model.create!(name: "n")
            created += 1
          rescue CoolId::MaxRetriesExceededError
            gave_up = true
            break
          end

          stored = model.pluck(field)
          expect(stored.uniq.length).to(eq(stored.length), "duplicate ids stored: #{stored.inspect}")
          expect(gave_up).to(be(true), "created #{created} records in an id space of #{space} without giving up")
          expect(created).to(eq(space))
        end
    end
  end
end

# rubocop:enable Lint/ConstantDefinitionInBlock
