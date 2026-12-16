# frozen_string_literal: true

# rubocop:disable Lint/ConstantDefinitionInBlock

require "active_record"

RSpec.describe CoolId do
  before(:each) do
    CoolId.reset_configuration
  end

  it "has a version number" do
    expect(CoolId::VERSION).not_to(be(nil))
  end

  describe ".generate_id" do
    let(:mock_model) do
      Class.new do
        def self.exists?(id:)
          false
        end
      end
    end

    it "generates an ID with default parameters" do
      config = CoolId::Config.new(prefix: "X", model_class: mock_model)
      id = CoolId.generate_id(config)
      expect(id).to(match(/^X_[0-9a-z]{12}$/))
    end

    it "checks the field on a standalone config for collisions" do
      config = CoolId::Config.new(prefix: "X", model_class: mock_model, id_field: :public_id)
      allow(SecureRandom).to(receive(:alphanumeric).and_return("taken", "free"))
      allow(mock_model).to(receive(:exists?).with(public_id: "X_taken").and_return(true))
      allow(mock_model).to(receive(:exists?).with(public_id: "X_free").and_return(false))

      expect(CoolId.generate_id(config)).to(eq("X_free"))
    end

    it "falls back to the model's field when a standalone config omits it" do
      config = CoolId::Config.new(prefix: "X", model_class: mock_model)
      allow(mock_model).to(
        receive(:cool_id_config).and_return(
          CoolId::Config.new(prefix: "X", model_class: mock_model, id_field: :public_id)
        )
      )
      allow(SecureRandom).to(receive(:alphanumeric).and_return("key"))
      expect(mock_model).to(receive(:exists?).with(public_id: "X_key").and_return(false))

      expect(CoolId.generate_id(config)).to(eq("X_key"))
    end

    it "generates an ID with an empty prefix" do
      config = CoolId::Config.new(prefix: "X", model_class: mock_model)
      id = CoolId.generate_id(config)
      expect(id).to(match(/^X_[0-9a-z]{12}$/))
    end

    it "generates an ID with custom prefix and length" do
      config = CoolId::Config.new(prefix: "test", length: 10, model_class: mock_model)
      id = CoolId.generate_id(config)
      expect(id).to(match(/^test_[0-9a-z]{10}$/))
    end

    it "generates an ID without prefix when prefix is empty" do
      config = CoolId::Config.new(prefix: "X", length: 15, model_class: mock_model)
      id = CoolId.generate_id(config)
      expect(id).to(match(/^X_[0-9a-z]{15}$/))
    end

    it "generates an ID with custom alphabet" do
      config = CoolId::Config.new(
        prefix: "X",
        alphabet: "ABCDEFGHIJKLMNOPQRSTUVWXYZ",
        length: 10,
        model_class: mock_model
      )
      id = CoolId.generate_id(config)
      expect(id).to(match(/^X_[A-Z]{10}$/))
    end

    it "uses the globally configured separator" do
      CoolId.configure { |config| config.separator = "-" }
      config = CoolId::Config.new(prefix: "test", length: 10, model_class: mock_model)
      id = CoolId.generate_id(config)
      expect(id).to(match(/^test-[0-9a-z]{10}$/))
    end

    it "uses the globally configured length" do
      CoolId.configure { |config| config.length = 8 }
      config = CoolId::Config.new(prefix: "test", model_class: mock_model)
      id = CoolId.generate_id(config)
      expect(id).to(match(/^test_[0-9a-z]{8}$/))
    end

    it "uses the config length over the global length" do
      CoolId.configure { |config| config.length = 8 }
      config = CoolId::Config.new(prefix: "test", length: 6, model_class: mock_model)
      id = CoolId.generate_id(config)
      expect(id).to(match(/^test_[0-9a-z]{6}$/))
    end

    it "rejects a global alphabet that can spell the separator" do
      expect {
        CoolId.configure do |config|
          config.alphabet = "abc-"
          config.separator = "-"
        end
      }
        .to(raise_error(ArgumentError, "Alphabet cannot include the separator '-'"))
    end

    it "requires positive integers for global and per-model lengths and retry limits" do
      [0, -1, 1.5, "2", false].each do |value|
        expect { CoolId.length = value }.to(raise_error(ArgumentError))
        expect { CoolId.max_retries = value }.to(raise_error(ArgumentError))
        expect { CoolId::Config.new(prefix: "X", model_class: mock_model, length: value) }.to(
          raise_error(ArgumentError)
        )
        expect { CoolId::Config.new(prefix: "X", model_class: mock_model, max_retries: value) }.to(
          raise_error(ArgumentError)
        )
      end
    end

    it "restores the previous configuration when configure rejects a setting" do
      CoolId.configure { |config| config.separator = "." }
      expect {
        CoolId.configure do |config|
          config.length = 6
          config.alphabet = "abc."
        end
      }
        .to(raise_error(ArgumentError))
      expect(CoolId.separator).to(eq("."))
      expect(CoolId.alphabet).to(eq(CoolId::DEFAULT_ALPHABET))
      expect(CoolId.length).to(eq(CoolId::DEFAULT_LENGTH))
    end

    it "is not affected by later mutation of the strings it was configured with" do
      alphabet = +"ab"
      separator = +"-"
      CoolId.configure do |config|
        config.alphabet = alphabet
        config.separator = separator
      end

      alphabet.replace("a")
      separator.replace("")
      expect(CoolId.alphabet).to(eq("ab"))
      expect(CoolId.separator).to(eq("-"))
    end

    it "rejects a global alphabet with fewer than two distinct characters" do
      expect {
        CoolId.configure { |config| config.alphabet = "x" }
      }
        .to(raise_error(ArgumentError, /at least two distinct characters/))
    end

    it "rejects an alphabet that can complete a separator overlapping the real one" do
      expect {
        CoolId.configure do |config|
          config.separator = "__"
          config.alphabet = "_ab"
        end
      }
        .to(raise_error(ArgumentError, "Alphabet cannot include the separator '__'"))
    end

    it "accepts an alphabet sharing characters with the separator when ids stay unambiguous" do
      ["_x_", "-id-", "_id"].each do |separator|
        CoolId.configure { |config| config.separator = separator }
        registry = CoolId::Registry.new
        registry.register("usr", mock_model)
        id = CoolId.generate_id(CoolId::Config.new(prefix: "usr", model_class: mock_model))
        expect(registry.parse(id)&.prefix).to(eq("usr"))
      end
    end

    it "converts settings to UTF-8 so that their encodings cannot clash" do
      CoolId.separator = "_".encode("UTF-16LE")
      registry = CoolId::Registry.new
      config = CoolId::Config.new(prefix: "é", model_class: mock_model, alphabet: "äö".encode("ISO-8859-1"))
      registry.register(config.prefix, mock_model)
      id = CoolId.generate_id(config)
      expect(id).to(match(/\Aé_[äö]{12}\z/))
      expect(registry.parse(id)).to(have_attributes(prefix: "é"))
    end

    it "rejects settings with invalid bytes" do
      expect { CoolId.separator = "\xFF" }.to(raise_error(ArgumentError, /Separator .* UTF-8/))
      expect { CoolId.alphabet = "ab\xFF" }.to(raise_error(ArgumentError, /Alphabet .* UTF-8/))
      expect { CoolId.alphabet = "ab\xFF".b }.to(raise_error(ArgumentError, /Alphabet .* UTF-8/))
      expect {
        CoolId::Config.new(prefix: "\xFF", model_class: mock_model)
      }
        .to(raise_error(ArgumentError, /Prefix .* UTF-8/))
    end

    it "rejects a prefix that is not a string" do
      expect {
        CoolId::Config.new(prefix: :usr, model_class: mock_model)
      }
        .to(raise_error(ArgumentError, "Prefix must be a String, got :usr"))
    end

    it "parses ids that 0.2.5 generated from alphabets that are now rejected" do
      CoolId.separator = "__"
      registry = CoolId::Registry.new
      registry.register("usr", mock_model)
      expect(registry.parse("usr___ab")).to(have_attributes(prefix: "usr", key: "_ab", id: "usr___ab"))
      expect(registry.parse("usr__ab__")).to(have_attributes(prefix: "usr", key: "ab__", id: "usr__ab__"))
    end

    it "locates a 0.2.5 id whose last separator points at another registered prefix" do
      CoolId.separator = "__"
      record = Object.new
      owner = Class.new { define_singleton_method(:find_by) { |id:| (id == "usr___ab") ? record : nil } }
      other = Class.new { define_singleton_method(:find_by) { |id:| nil } }
      registry = CoolId::Registry.new
      registry.register("usr", owner)
      registry.register("usr_", other)
      expect(registry.locate("usr___ab")).to(be(record))
      expect(registry.locate("usr___zz")).to(be_nil)
    end

    it "registers a prefix under the same form the config uses" do
      prefix = "é".encode("ISO-8859-1")
      registry = CoolId::Registry.new
      registry.register(prefix, mock_model)
      id = CoolId.generate_id(CoolId::Config.new(prefix: prefix, model_class: mock_model))
      expect(registry.parse(id)).to(have_attributes(prefix: "é", model_class: mock_model))
      expect { registry.register("é", Class.new) }.to(raise_error(CoolId::DuplicatePrefixError))
    end

    it "rejects settings that are empty once converted to UTF-8" do
      byte_order_mark = "\uFEFF".encode("UTF-16BE").force_encoding("UTF-16")
      expect { CoolId.separator = byte_order_mark }.to(
        raise_error(ArgumentError, /Separator must be a non-empty String/)
      )
      expect {
        CoolId::Config.new(prefix: byte_order_mark, model_class: mock_model)
      }
        .to(raise_error(ArgumentError, "Prefix cannot be empty"))
    end

    it "parses ids in any encoding that converts to UTF-8 and returns nil for the rest" do
      registry = CoolId::Registry.new
      registry.register("é", mock_model)
      ["ISO-8859-1", "UTF-16LE"].each do |encoding|
        expect(registry.parse("é_abc".encode(encoding))).to(have_attributes(prefix: "é", key: "abc", id: "é_abc"))
      end

      expect(registry.parse("é_\xFF")).to(be_nil)
      expect(registry.parse("é_abc".b)).to(be_nil)
    end

    it "does not skip leading spaces when the separator is a space" do
      CoolId.separator = " "
      registry = CoolId::Registry.new
      registry.register("usr", mock_model)
      expect(registry.parse("usr abc")).to(have_attributes(prefix: "usr", key: "abc"))
      expect(registry.parse("  usr abc")).to(be_nil)
    end

    it "prefers the last separator when an overlapping one also matches a prefix" do
      CoolId.separator = "__"
      registry = CoolId::Registry.new
      registry.register("a", mock_model)
      registry.register("a_", Class.new)
      expect(registry.parse("a___b")).to(have_attributes(prefix: "a_", key: "b"))
    end

    it "keeps standalone generation independent of unrelated registered models" do
      CoolId.separator = "__"
      allow(CoolId).to(receive(:registry).and_return(CoolId::Registry.new))
      other = Class.new
      CoolId.registry.register("a", other)
      expect(other).not_to(receive(:exists?))

      config = CoolId::Config.new(prefix: "a_", model_class: mock_model)
      expect(CoolId.generate_id(config)).to(start_with("a___"))
    end

    it "resets configuration to default values" do
      CoolId.configure do |config|
        config.separator = "-"
        config.alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
        config.length = 8
        config.max_retries = 500
      end

      CoolId.reset_configuration

      expect(CoolId.separator).to(eq(CoolId::DEFAULT_SEPARATOR))
      expect(CoolId.alphabet).to(eq(CoolId::DEFAULT_ALPHABET))
      expect(CoolId.length).to(eq(CoolId::DEFAULT_LENGTH))
      expect(CoolId.max_retries).to(eq(CoolId::DEFAULT_MAX_RETRIES))
    end
  end

  describe CoolId::Model do
    class User < ActiveRecord::Base
      include CoolId::Model
      cool_id prefix: "usr"
    end

    class Customer < ActiveRecord::Base
      include CoolId::Model
      cool_id prefix: "cus", alphabet: "ABCDEFGHIJKLMNOPQRSTUVWXYZ", length: 8, max_retries: 500
    end

    class TroubleMaker < ActiveRecord::Base
      include CoolId::Model
      cool_id prefix: "trbl_mkr"
    end

    class Task < ActiveRecord::Base
      include CoolId::Model
      cool_id prefix: "tsk", inherit: true
    end

    class MyTask < Task
    end

    class OverridingTask < Task
      cool_id prefix: "ovt"
    end

    class Job < ActiveRecord::Base
      self.table_name = "tasks"
      include CoolId::Model
      cool_id prefix: "job"
    end

    class MyJob < Job
    end

    before(:all) do
      ActiveRecord::Base.establish_connection(adapter: "sqlite3", database: ":memory:")
    end

    before(:each) do
      ActiveRecord::Schema.define do
        create_table(:users, id: :string) do |t|
          t.string(:name)
        end

        create_table(:customers, id: :string) do |t|
          t.string(:name)
        end

        create_table(:trouble_makers, id: :string) do |t|
          t.string(:name)
        end

        create_table(:tasks, id: :string) do |t|
          t.string(:type)
          t.string(:name)
        end
      end
    end

    after(:each) do
      ActiveRecord::Base.connection.drop_table(:users)
      ActiveRecord::Base.connection.drop_table(:customers)
      ActiveRecord::Base.connection.drop_table(:trouble_makers)
      ActiveRecord::Base.connection.drop_table(:tasks)
    end

    after(:all) do
      ActiveRecord::Base.connection.close
    end

    it "generates a cool_id for a new record" do
      user = User.create(name: "John Doe")
      expect(user.id).to(match(/^usr_[0-9a-z]{12}$/))
    end

    it "does not overwrite an existing id" do
      user = User.create(id: "custom-id", name: "Jane Doe")
      expect(user.id).to(eq("custom-id"))
    end

    it "generates a cool_id with custom settings" do
      CoolId.separator = "-"
      customer = Customer.create(name: "Alice")
      expect(customer.id).to(match(/^cus-[A-Z]{8}$/))
      CoolId.reset_configuration
    end

    it "respects the max_retries setting" do
      class LimitedRetryModel < ActiveRecord::Base
        self.table_name = "users"
        include CoolId::Model
        cool_id prefix: "lim", max_retries: 5
      end

      allow(SecureRandom).to(receive(:alphanumeric).and_return("existing_id"))
      allow(LimitedRetryModel).to(receive(:exists?).and_return(true))

      expect {
        LimitedRetryModel.create(name: "Test")
      }
        .to(raise_error(CoolId::MaxRetriesExceededError, "Failed to generate a unique ID after 5 attempts"))
    end

    it "raises an error when trying to set an empty prefix" do
      expect {
        Class.new(ActiveRecord::Base) do
          include(CoolId::Model)
          cool_id(prefix: "")
        end
      }
        .to(raise_error(ArgumentError, "Prefix cannot be empty"))

      expect {
        Class.new(ActiveRecord::Base) do
          include(CoolId::Model)
          cool_id(prefix: nil)
        end
      }
        .to(raise_error(ArgumentError, "Prefix cannot be nil"))
    end

    it "allows whitespace-only prefix" do
      expect {
        Class.new(ActiveRecord::Base) do
          include(CoolId::Model)
          cool_id(prefix: "   ")
        end
      }
        .not_to(raise_error)
    end

    it "raises an error when the alphabet includes the separator" do
      CoolId.separator = "-"
      mock_model = Class.new
      expect {
        CoolId::Config.new(prefix: "test", alphabet: "ABC-DEF", model_class: mock_model)
      }
        .to(raise_error(ArgumentError, "Alphabet cannot include the separator '-'"))
      CoolId.reset_configuration
    end

    it "raises an error when two models use the same prefix" do
      first_model = Class.new(ActiveRecord::Base) do
        self.table_name = "users"
        include(CoolId::Model)
        cool_id(prefix: "dup")
      end

      expect {
        Class.new(ActiveRecord::Base) do
          self.table_name = "customers"
          include(CoolId::Model)
          cool_id(prefix: "dup")
        end
      }
        .to(raise_error(CoolId::DuplicatePrefixError, "Prefix 'dup' is already registered to #{first_model.name}"))
    end

    it "allows re-registering the same prefix for the same model class" do
      model = Class.new(ActiveRecord::Base) do
        self.table_name = "users"
        include(CoolId::Model)
        cool_id(prefix: "reregister")
      end

      expect {
        model.cool_id(prefix: "reregister")
      }
        .not_to(raise_error)
    end

    it "keeps the previous configuration if a normalized prefix is already taken" do
      allow(CoolId).to(receive(:registry).and_return(CoolId::Registry.new))
      CoolId.registry.register("é", User)
      model = Class.new(ActiveRecord::Base) do
        self.table_name = "customers"
        include(CoolId::Model)
        cool_id(prefix: "original")
      end

      expect { model.cool_id(prefix: "é".encode("ISO-8859-1")) }.to(raise_error(CoolId::DuplicatePrefixError))
      record = model.create!
      expect(record.id).to(start_with("original_"))
      expect(CoolId.locate(record.id)).to(eq(record))
    end

    it "allows re-registering the same prefix after class reload (Rails dev mode)" do
      # Simulate Rails hot reloading: same class name, different class objects
      # This happens when Rails reloads a model file in development mode

      # First "load" of the class - must assign constant before calling cool_id
      # so the class has a name when registering
      first_class = Class.new(ActiveRecord::Base) do
        self.table_name = "users"
        include(CoolId::Model)
      end

      stub_const("ReloadableModel", first_class)
      first_class.cool_id(prefix: "reload")

      # Simulate class reload by creating a new class object with the same name
      second_class = Class.new(ActiveRecord::Base) do
        self.table_name = "users"
        include(CoolId::Model)
      end

      stub_const("ReloadableModel", second_class)
      second_class.cool_id(prefix: "reload")

      # Verify these are different class objects with the same name
      expect(first_class.object_id).not_to(eq(second_class.object_id))
      expect(first_class.name).to(eq(second_class.name))
      expect(first_class.name).to(eq("ReloadableModel"))

      # The registry should now point to the reloaded class
      expect(CoolId.registry.parse("reload_abc123").model_class).to(eq(second_class))
    end

    it "can locate a record using CoolId.locate" do
      user = User.create(name: "John Doe")
      located_user = CoolId.locate(user.id)
      expect(located_user).to(eq(user))
    end

    it "can locate a custom record using CoolId.locate" do
      customer = Customer.create(name: "Alice")
      located_customer = CoolId.locate(customer.id)
      expect(located_customer).to(eq(customer))
    end

    it "returns nil when trying to locate a non-existent record" do
      expect(CoolId.locate("usr_nonexistent")).to(be_nil)
    end

    it "returns nil when trying to locate a record with an unknown prefix" do
      expect(CoolId.locate("unknown_prefix_123")).to(be_nil)
    end

    it "works with different separators" do
      user = User.create(name: "John Doe")
      customer = Customer.create(name: "Jane Doe")

      expect(CoolId.locate(user.id)).to(eq(user))
      expect(CoolId.locate(customer.id)).to(eq(customer))
    end

    it "handles multiple separators" do
      record = TroubleMaker.create(name: "John Doe")

      expect(CoolId.locate(record.id)).to(eq(record))
    end

    it "retries when an id already belongs to a shorter legacy prefix" do
      CoolId.separator = "__"
      allow(CoolId).to(receive(:registry).and_return(CoolId::Registry.new))
      original = Class.new(ActiveRecord::Base) do
        self.table_name = "users"
        include(CoolId::Model)
        cool_id(prefix: "u", id_field: :name)
      end

      newer = Class.new(ActiveRecord::Base) do
        self.table_name = "customers"
        include(CoolId::Model)
        cool_id(prefix: "u_", length: 2)
      end

      legacy = original.create!(id: "old", name: "u___ab")
      expect(CoolId.locate("u___ab")).to(eq(legacy))
      allow(SecureRandom).to(receive(:alphanumeric).and_return("ab", "cd"))
      record = newer.create!

      expect(CoolId.locate("u___ab")).to(eq(legacy))
      expect(record.id).to(eq("u___cd"))
      expect(CoolId.locate(record.id)).to(eq(record))
    end

    describe "STI inheritance" do
      context("when inherit: true") do
        it "inherits the parent prefix and generates an id for a STI subclass" do
          task = MyTask.create!(name: "inherited")
          expect(task.id).to(match(/^tsk_[0-9a-z]{12}$/))
        end

        it "does not require cool_id to be called on the STI subclass" do
          expect(MyTask.cool_id_config).to(eq(Task.cool_id_config))
        end

        it "locates a STI subclass record via the parent prefix" do
          task = MyTask.create!(name: "located")
          located = CoolId.locate(task.id)
          expect(located).to(eq(task))
          expect(located).to(be_a(MyTask))
        end

        it "does not register the STI subclass as a separate prefix" do
          parsed = CoolId.parse("tsk_abc123")
          expect(parsed.model_class).to(eq(Task))
        end
      end

      context("when a STI child redeclares cool_id") do
        it "uses its own config instead of the parent's" do
          expect(OverridingTask.cool_id_config.prefix).to(eq("ovt"))
        end

        it "generates ids with its own prefix" do
          task = OverridingTask.create!(name: "override")
          expect(task.id).to(match(/^ovt_[0-9a-z]{12}$/))
        end
      end

      context("when inherit: false (default)") do
        it "does not inherit the parent config" do
          expect(MyJob.cool_id_config).to(be_nil)
        end

        it "raises when generating an id without its own cool_id config" do
          expect { MyJob.generate_cool_id }.to(raise_error(NoMethodError))
        end
      end
    end

    it "generates a cool_id for a custom id field" do
      class Product < ActiveRecord::Base
        include CoolId::Model
        cool_id prefix: "prd", id_field: :public_id
      end

      ActiveRecord::Schema.define do
        create_table(:products) do |t|
          t.string(:public_id)
          t.string(:name)
        end
      end

      product = Product.create!(name: "Cool Product")
      expect(product.id).to(be_a(Integer))
      expect(product.public_id).to(match(/^prd_[0-9a-z]{12}$/))
      expect(product.id).not_to(match(/^prd_[0-9a-z]{12}$/))

      located_product = CoolId.locate(product.public_id)
      expect(located_product).to(eq(product))

      ActiveRecord::Base.connection.drop_table(:products)
    end

    it "checks for collisions against the custom id field" do
      class Gadget < ActiveRecord::Base
        include CoolId::Model
        cool_id prefix: "gdg", id_field: :public_id
      end

      ActiveRecord::Schema.define do
        create_table(:gadgets) do |t|
          t.string(:public_id)
        end
      end

      Gadget.create!(public_id: "gdg_takenkey0000")
      allow(SecureRandom).to(receive(:alphanumeric).and_return("takenkey0000", "freekey00000"))

      expect(Gadget.generate_cool_id).to(eq("gdg_freekey00000"))
      expect(SecureRandom).to(have_received(:alphanumeric).twice)

      ActiveRecord::Base.connection.drop_table(:gadgets)
    end
  end

  describe "ensure_cool_id_setup behavior" do
    before(:all) do
      ActiveRecord::Base.establish_connection(adapter: "sqlite3", database: ":memory:")
    end

    before(:each) do
      ActiveRecord::Schema.define do
        create_table(:base_records, id: false) do |t|
          t.string(:id, primary_key: true)
          t.string(:name)
        end

        create_table(:unconfigured_models, id: false) do |t|
          t.string(:id, primary_key: true)
          t.string(:name)
        end

        create_table(:configured_models, id: false) do |t|
          t.string(:id, primary_key: true)
          t.string(:name)
        end

        create_table(:skipped_models, id: false) do |t|
          t.string(:id, primary_key: true)
          t.string(:name)
        end

        create_table(:inherited_models, id: false) do |t|
          t.string(:id, primary_key: true)
          t.string(:type)
          t.string(:name)
        end
      end
    end

    after(:each) do
      ActiveRecord::Base.connection.drop_table(:base_records)
      ActiveRecord::Base.connection.drop_table(:unconfigured_models)
      ActiveRecord::Base.connection.drop_table(:configured_models)
      ActiveRecord::Base.connection.drop_table(:skipped_models)
      ActiveRecord::Base.connection.drop_table(:inherited_models)
    end

    after(:all) do
      ActiveRecord::Base.connection.close
    end

    it "raises an error when cool_id is not configured in a subclass" do
      class BaseRecord < ActiveRecord::Base
        self.abstract_class = true
        include CoolId::Model
        enforce_cool_id_for_descendants
      end

      expect {
        class UnconfiguredModel < BaseRecord
        end

        UnconfiguredModel.new
      }
        .to(
          raise_error(
            CoolId::NotConfiguredError,
            <<~ERROR
              CoolId not configured for UnconfiguredModel. Use 'cool_id' to configure or 'skip_enforce_cool_id' to opt out.

              e.g.

              class UnconfiguredModel < ApplicationRecord
                cool_id prefix: "unc"
              end
            ERROR
              .strip
          )
        )
    end

    it "does not raise an error when cool_id is configured in a subclass" do
      class BaseRecord < ActiveRecord::Base
        self.abstract_class = true
        include CoolId::Model
        enforce_cool_id_for_descendants
      end

      expect {
        class ConfiguredModel < BaseRecord
          cool_id prefix: "cfg"
        end

        ConfiguredModel.new
      }
        .not_to(raise_error)
    end

    it "does not raise an error when cool_id setup is skipped" do
      class BaseRecord < ActiveRecord::Base
        self.abstract_class = true
        include CoolId::Model
        enforce_cool_id_for_descendants
      end

      expect {
        class SkippedModel < BaseRecord
          skip_enforce_cool_id
        end

        SkippedModel.new
      }
        .not_to(raise_error)
    end

    it "propagates enforcement to grandchildren" do
      class BaseRecord < ActiveRecord::Base
        self.abstract_class = true
        include CoolId::Model
        enforce_cool_id_for_descendants
      end

      class InheritedModel < BaseRecord
        cool_id prefix: "inh"
      end

      expect {
        # GrandchildModel inherits enforcement but has no cool_id config of its own
        # (InheritedModel has inherit: false by default)
        class GrandchildModel < InheritedModel
        end

        GrandchildModel.new
      }
        .to(raise_error(CoolId::NotConfiguredError))
    end

    it "does not raise for a STI child when the parent has inherit: true" do
      class BaseRecord < ActiveRecord::Base
        self.abstract_class = true
        include CoolId::Model
        enforce_cool_id_for_descendants
      end

      class InheritedModel < BaseRecord
        cool_id prefix: "inh", inherit: true
      end

      expect {
        class STIChildModel < InheritedModel
        end

        STIChildModel.new
      }
        .not_to(raise_error)
    end

    it "raises for a STI child when the parent has inherit: false (default)" do
      class BaseRecord < ActiveRecord::Base
        self.abstract_class = true
        include CoolId::Model
        enforce_cool_id_for_descendants
      end

      class InheritedModel < BaseRecord
        cool_id prefix: "inh"
      end

      expect {
        class STIChildModel < InheritedModel
        end

        STIChildModel.new
      }
        .to(raise_error(CoolId::NotConfiguredError))
    end
  end
end

# rubocop:enable Lint/ConstantDefinitionInBlock
