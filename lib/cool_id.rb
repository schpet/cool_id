# frozen_string_literal: true

require_relative "cool_id/version"
require "securerandom"
require "active_support/concern"

# The CoolId module provides functionality for generating and managing unique identifiers.
module CoolId
  # Error raised when CoolId is not configured for a model.
  class NotConfiguredError < StandardError
  end

  # Error raised when the maximum number of retries is exceeded while generating a unique ID.
  class MaxRetriesExceededError < StandardError
  end

  # Error raised when a prefix is already registered to another model.
  class DuplicatePrefixError < StandardError
  end

  # Default separator used in generated IDs.
  DEFAULT_SEPARATOR = "_"

  # Default alphabet used for generating IDs.
  DEFAULT_ALPHABET = "0123456789abcdefghijklmnopqrstuvwxyz"

  # Default length of the generated ID (excluding prefix and separator).
  DEFAULT_LENGTH = 12

  # Default maximum number of retries when generating a unique ID.
  DEFAULT_MAX_RETRIES = 1000

  # Struct representing a parsed CoolId.
  # @attr [String] key The unique part of the ID (excluding prefix and separator).
  # @attr [String] prefix The prefix of the ID.
  # @attr [String] id The full ID (prefix + separator + key).
  # @attr [Class] model_class The ActiveRecord model class associated with this ID.
  # @attr [Symbol] id_field The field in the model used to store the ID.
  Id = Struct.new(:key, :prefix, :id, :model_class, :id_field)

  class << self
    # @!attribute [rw] separator
    #   @return [String] The separator used in generated IDs.
    # @!attribute [rw] alphabet
    #   @return [String] The alphabet used for generating IDs.
    # @!attribute [rw] length
    #   @return [Integer] The length of the generated ID (excluding prefix and separator).
    # @!attribute [rw] max_retries
    #   @return [Integer] The maximum number of retries when generating a unique ID.
    # @!attribute [rw] id_field
    #   @return [Symbol, nil] The default field to use for storing the ID in models.
    attr_accessor :id_field
    attr_reader :separator, :alphabet, :length, :max_retries

    # @param value [String] The separator used in generated IDs. Must be a non-empty String.
    # @raise [ArgumentError] If the separator is empty or not a String.
    def separator=(value)
      separator = value.is_a?(String) ? to_utf8!("Separator", value) : ""
      raise ArgumentError, "Separator must be a non-empty String, got #{value.inspect}" if separator.empty?
      @separator = -separator
    end

    # @param value [String] The alphabet used for generating IDs. Must contain at least two distinct characters.
    # @raise [ArgumentError] If the alphabet is not usable for generation.
    def alphabet=(value)
      @alphabet = -validate_alphabet!(value)
    end

    # @param value [Integer] The length of the generated ID (excluding prefix and separator). Must be at least 1.
    # @raise [ArgumentError] If the length is not a positive Integer.
    def length=(value)
      @length = validate_length!(value)
    end

    # @param value [Integer] The maximum number of retries when generating a unique ID. Must be at least 1.
    # @raise [ArgumentError] If the value is not a positive Integer.
    def max_retries=(value)
      @max_retries = validate_max_retries!(value)
    end

    # Converts a setting to UTF-8, so that the parts of an ID can always be joined and compared.
    # @param name [String] The name of the setting, for the error message.
    # @param value [String] The value to convert.
    # @return [String] The value in UTF-8.
    # @raise [ArgumentError] If the value has invalid bytes or cannot be converted.
    def to_utf8!(name, value)
      raise ArgumentError, "#{name} must be valid UTF-8, got #{value.inspect}" unless value.valid_encoding?
      value.encode(Encoding::UTF_8)
    rescue EncodingError
      raise ArgumentError, "#{name} must be convertible to UTF-8, got #{value.inspect}"
    end

    # @param value [String] The prefix to validate.
    # @return [String] The validated prefix, in UTF-8.
    # @raise [ArgumentError] If the prefix is nil, empty, not a String or not valid text.
    def validate_prefix!(value)
      raise ArgumentError, "Prefix cannot be nil" if value.nil?
      raise ArgumentError, "Prefix must be a String, got #{value.inspect}" unless value.is_a?(String)
      prefix = to_utf8!("Prefix", value)
      raise ArgumentError, "Prefix cannot be empty" if prefix.empty?
      prefix
    end

    # Checks that an alphabet can drive SecureRandom.alphanumeric: a String with at least two distinct
    # characters. (Ruby's Random::Formatter#choose loops forever on an alphabet of size 0 or 1.)
    # @param value [String] The alphabet to validate.
    # @return [String] The validated alphabet, in UTF-8.
    # @raise [ArgumentError] If the alphabet is not a String, is not valid text or has fewer than two distinct characters.
    def validate_alphabet!(value)
      raise ArgumentError, "Alphabet must be a String, got #{value.inspect}" unless value.is_a?(String)
      value = to_utf8!("Alphabet", value)
      if value.chars.uniq.length < 2
        raise ArgumentError, "Alphabet must contain at least two distinct characters, got #{value.inspect}"
      end

      value
    end

    # If the alphabet lacks a separator character, the last occurrence of that
    # character cannot move any farther right. This rules out overlapping matches too.
    # @param alphabet [String] The alphabet to check.
    # @param separator [String] The separator the alphabet must not overlap with.
    # @return [String] The alphabet.
    # @raise [ArgumentError] If a key could complete another separator.
    def validate_alphabet_separator!(alphabet, separator)
      if (separator.chars - alphabet.chars).empty?
        raise ArgumentError, "Alphabet cannot include the separator '#{separator}'"
      end

      alphabet
    end

    # @param value [Integer] The length to validate.
    # @return [Integer] The validated length.
    # @raise [ArgumentError] If the length is not an Integer of at least 1.
    def validate_length!(value)
      unless value.is_a?(Integer) && value >= 1
        raise ArgumentError, "Length must be an Integer of at least 1, got #{value.inspect}"
      end

      value
    end

    # @param value [Integer] The retry limit to validate.
    # @return [Integer] The validated retry limit.
    # @raise [ArgumentError] If the value is not an Integer of at least 1.
    def validate_max_retries!(value)
      unless value.is_a?(Integer) && value >= 1
        raise ArgumentError, "max_retries must be an Integer of at least 1, got #{value.inspect}"
      end

      value
    end

    # Configures the CoolId module. The alphabet and separator are checked against each other once
    # the block has run, so settings can be assigned in any order. If any setting is rejected the
    # previous configuration is restored before the error propagates.
    # @yield [self] Gives itself to the block.
    # @return [void]
    # @raise [ArgumentError] If a setting is invalid or the alphabet cannot be used with the separator.
    def configure
      previous = [@separator, @alphabet, @length, @max_retries, @id_field]
      yield self
      validate_alphabet_separator!(alphabet, separator)
    rescue ArgumentError
      @separator, @alphabet, @length, @max_retries, @id_field = previous
      raise
    end

    # Resets the configuration to default values.
    # @return [void]
    def reset_configuration
      self.separator = DEFAULT_SEPARATOR
      self.alphabet = DEFAULT_ALPHABET
      self.length = DEFAULT_LENGTH
      self.max_retries = DEFAULT_MAX_RETRIES
      self.id_field = nil
    end

    # @return [Registry] The default registry that keeps track of which prefixes are associated with which model classes.
    def registry
      @prefix_map ||= Registry.new
    end

    # Generates a unique ID based on the given configuration.
    # The effective alphabet and separator are re-checked here because either can be changed
    # globally after a model's configuration was validated.
    # @param config [Config] The configuration for ID generation.
    # @return [String] A unique ID.
    # @raise [ArgumentError] If the effective alphabet cannot be used with the separator.
    # @raise [MaxRetriesExceededError] If unable to generate a unique ID within the maximum number of retries.
    def generate_id(config)
      alphabet = validate_alphabet!(config.alphabet || @alphabet)
      chars = validate_alphabet_separator!(alphabet, separator).chars
      length = config.length || @length
      max_retries = config.max_retries || @max_retries
      id_field = config.id_field || resolve_cool_id_field(config.model_class)

      retries = 0
      loop do
        nano_id = SecureRandom.alphanumeric(length, chars: chars)
        full_id = "#{config.prefix}#{separator}#{nano_id}"
        unless config.model_class.exists?(id_field => full_id) || registry.legacy_collision?(full_id, config)
          return full_id
        end

        retries += 1
        if retries >= max_retries
          raise MaxRetriesExceededError, "Failed to generate a unique ID after #{max_retries} attempts"
        end
      end
    end

    # Resolves the field (column) to use for storing the CoolId in a model.
    # @param model_class [Class] The ActiveRecord model class.
    # @return [Symbol] The field to use for storing the CoolId.
    def resolve_cool_id_field(model_class)
      model_field = model_class.cool_id_config&.id_field if model_class.respond_to?(:cool_id_config)
      model_field || CoolId.id_field || (model_class.respond_to?(:primary_key) ? model_class.primary_key : :id)
    end
  end

  self.separator = DEFAULT_SEPARATOR
  self.alphabet = DEFAULT_ALPHABET
  self.length = DEFAULT_LENGTH
  self.max_retries = DEFAULT_MAX_RETRIES

  # Registry for managing prefixes and model classes.
  class Registry
    def initialize
      @prefix_map = {}
    end

    # Registers a prefix with a model class.
    # @param prefix [String] The prefix to register.
    # @param model_class [Class] The ActiveRecord model class to associate with the prefix.
    # @return [void]
    # @raise [ArgumentError] If the prefix is nil, empty, not a String or not valid text.
    # @raise [DuplicatePrefixError] If the prefix is already registered to a different model.
    def register(prefix, model_class)
      prefix = CoolId.validate_prefix!(prefix)
      existing = @prefix_map[prefix]
      if existing
        same_class = if existing.name && model_class.name
          existing.name == model_class.name
        else
          existing == model_class
        end

        unless same_class
          raise DuplicatePrefixError, "Prefix '#{prefix}' is already registered to #{existing.name}"
        end
      end

      @prefix_map[prefix] = model_class
    end

    # Locates a record by its CoolId.
    # @param id [String] The CoolId to look up.
    # @return [ActiveRecord::Base, nil] The found record, or nil if not found.
    def locate(id)
      candidates(id).each do |parsed|
        record = parsed.model_class.find_by(parsed.id_field => parsed.id)
        return record if record
      end

      nil
    end

    # Parses a CoolId into its components.
    # @param id [String] The CoolId to parse.
    # @return [Id, nil] The parsed Id object, or nil if parsing fails.
    def parse(id)
      candidates(id).first
    end

    # An older record can have the same ID under a different prefix. Do not
    # let a new record take precedence over it in locate.
    def legacy_collision?(id, config)
      # Only multi-character separators can overlap. String#split also
      # treats a single space specially, collapsing runs of whitespace.
      return false if CoolId.separator.length == 1 && CoolId.separator != " "
      return false unless @prefix_map[config.prefix] == config.model_class

      candidates(id).any? do |candidate|
        candidate.prefix != config.prefix && candidate.model_class.exists?(candidate.id_field => id)
      end
    end

    private

    # Lists the ways an ID can be split into a registered prefix and a key, best first.
    # Generated IDs always split at the last separator (see CoolId.validate_alphabet_separator!).
    # The split used up to 0.2.5 comes second, because those versions accepted alphabets that could
    # spell the separator. They could generate IDs such as "usr___ab" and "usr__ab__" (prefix "usr",
    # separator "__"), which must stay locatable.
    # @param id [String] The CoolId to parse.
    # @return [Array<Id>] The possible Ids, empty if parsing fails.
    def candidates(id)
      separator = CoolId.separator
      return [] unless id.valid_encoding?
      id = id.encode(Encoding::UTF_8)

      last_split = id.rpartition(separator).first
      legacy_split = id.split(separator)[0..-2].join(separator)
      [last_split, legacy_split].uniq.filter_map do |prefix|
        model_class = @prefix_map[prefix]
        # split(" ") skips leading and repeated spaces, so the rejoined prefix may not match the ID.
        next unless model_class && id.start_with?("#{prefix}#{separator}")
        key = id[(prefix.length + separator.length)..]
        next if key.empty?
        Id.new(key, prefix, id, model_class, CoolId.resolve_cool_id_field(model_class))
      end

    rescue EncodingError
      []
    end
  end

  # Configuration class for CoolId generation.
  class Config
    # @return [String] The prefix for generated IDs.
    attr_reader :prefix

    # @return [Integer, nil] The length of the generated ID (excluding prefix and separator).
    attr_reader :length

    # @return [String, nil] The alphabet to use for generating IDs.
    attr_reader :alphabet

    # @return [Integer, nil] The maximum number of retries when generating a unique ID.
    attr_reader :max_retries

    # @return [Class] The ActiveRecord model class associated with this configuration.
    attr_reader :model_class

    # @return [Symbol, nil] The field to use for storing the ID in the model.
    attr_reader :id_field

    # @return [Boolean] Whether STI subclasses inherit this configuration.
    attr_reader :inherit

    # Initializes a new Config instance.
    # @param prefix [String] The prefix for generated IDs.
    # @param model_class [Class] The ActiveRecord model class.
    # @param length [Integer, nil] The length of the generated ID (excluding prefix and separator).
    # @param alphabet [String, nil] The alphabet to use for generating IDs.
    # @param max_retries [Integer, nil] The maximum number of retries when generating a unique ID.
    # @param id_field [Symbol, nil] The field to use for storing the ID in the model.
    # @param inherit [Boolean] Whether STI subclasses inherit this configuration (default: false).
    def initialize(prefix:, model_class:, length: nil, alphabet: nil, max_retries: nil, id_field: nil, inherit: false)
      @prefix = -CoolId.validate_prefix!(prefix)
      @length = length.nil? ? nil : CoolId.validate_length!(length)
      @alphabet = validate_alphabet(alphabet)&.then { |value| -value }
      @max_retries = max_retries.nil? ? nil : CoolId.validate_max_retries!(max_retries)
      @model_class = model_class
      @id_field = id_field
      @inherit = inherit
    end

    private

    # Validates the alphabet against the separator configured at this time.
    # @param value [String, nil] The alphabet to validate.
    # @return [String, nil] The validated alphabet.
    # @raise [ArgumentError] If the alphabet is unusable or includes the separator.
    def validate_alphabet(value)
      return nil if value.nil?
      CoolId.validate_alphabet_separator!(CoolId.validate_alphabet!(value), CoolId.separator)
    end
  end

  # Module to be included in ActiveRecord models for CoolId functionality.
  module Model
    extend ActiveSupport::Concern

    class_methods do
      # @!attribute [rw] cool_id_setup_required
      #   @return [Boolean] Whether CoolId setup is required for this model.
      attr_writer :cool_id_config
      attr_accessor :cool_id_setup_required

      # Returns the CoolId config for this model.
      # For STI subclasses, inherits from the superclass when the parent config has inherit: true.
      # @return [Config, nil]
      def cool_id_config
        return @cool_id_config if @cool_id_config
        parent_config = superclass.respond_to?(:cool_id_config) ? superclass.cool_id_config : nil
        parent_config if parent_config&.inherit
      end

      # Configures CoolId for this model.
      # @param options [Hash] Options for configuring CoolId.
      # @option options [String] :prefix The prefix for generated IDs.
      # @option options [Integer] :length The length of the generated ID (excluding prefix and separator).
      # @option options [String] :alphabet The alphabet to use for generating IDs.
      # @option options [Integer] :max_retries The maximum number of retries when generating a unique ID.
      # @option options [Symbol] :id_field The field to use for storing the ID in the model.
      # @return [void]
      def cool_id(options)
        config = Config.new(**options, model_class: self)
        CoolId.registry.register(config.prefix, self)
        @cool_id_config = config
      end

      # Generates a new CoolId for this model.
      # @return [String] A new CoolId.
      def generate_cool_id
        CoolId.generate_id(cool_id_config)
      end

      # Enforces CoolId setup for all descendants of this model.
      # @return [void]
      def enforce_cool_id_for_descendants
        @cool_id_setup_required = true
      end

      # Skips enforcing CoolId setup for this model.
      # @return [void]
      def skip_enforce_cool_id
        @cool_id_setup_required = false
      end

      # Inherits CoolId setup requirements to subclasses.
      # @param subclass [Class] The subclass inheriting from this model.
      # @return [void]
      def inherited(subclass)
        super
        if @cool_id_setup_required && !subclass.instance_variable_defined?(:@cool_id_setup_required)
          subclass.instance_variable_set(:@cool_id_setup_required, true)
        end
      end
    end

    included do
      before_create :set_cool_id
      after_initialize :ensure_cool_id_configured

      private

      # Sets the CoolId for the model instance before creation.
      # @return [void]
      def set_cool_id
        id_field = CoolId.resolve_cool_id_field(self.class)
        self[id_field] = self.class.generate_cool_id if self[id_field].blank?
      end

      # Ensures that CoolId is configured for the model.
      # @raise [NotConfiguredError] If CoolId is not configured and setup is required.
      # @return [void]
      def ensure_cool_id_configured
        if self.class.cool_id_setup_required && self.class.cool_id_config.nil?
          suggested_prefix = self.class.name.downcase[0..2]
          raise(
            NotConfiguredError,
            "CoolId not configured for #{self.class}. Use 'cool_id' to configure or 'skip_enforce_cool_id' to opt out.\n\ne.g.\n\nclass #{self.class} < ApplicationRecord\n  cool_id prefix: \"#{suggested_prefix}\"\nend"
          )
        end
      end
    end
  end

  # Locates a record by its CoolId.
  # @param id [String] The CoolId to look up.
  # @return [ActiveRecord::Base, nil] The found record, or nil if not found.
  def self.locate(id)
    registry.locate(id)
  end

  # Parses a CoolId into its components.
  # @param id [String] The CoolId to parse.
  # @return [Id, nil] The parsed Id object, or nil if parsing fails.
  def self.parse(id)
    registry.parse(id)
  end
end
