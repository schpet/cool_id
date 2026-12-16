# Changelog

## [Unreleased]

## [0.3.0] - 2026-12-16

### Added

- Rails models using single-table inheritance can now set `cool_id prefix: "t", inherit: true` on the parent. Subclasses share its ID configuration and `CoolId.locate` returns the correct subclass.
- property-based tests (PropCheck) for the generate/parse round trip, parse totality, and uniqueness under collision pressure

### Fixed

- the uniqueness check while generating an id looked at the primary key even when `id_field` pointed at another column, so collisions on that column were never detected
- ids with a multi-character separator and a prefix ending in a separator character (e.g. prefix `"a_"`, separator `"__"`) could not be parsed or located
- with overlapping prefixes such as `"u"` and `"u_"` and separator `"__"`, `parse` prefers the longer prefix for `"u___ab"`. `locate` checks that model first, then falls back to the legacy prefix. generation retries if either model already has that id
- a rejected duplicate prefix no longer replaces a model's working configuration
- `CoolId.parse` and `CoolId.locate` return nil instead of raising when given a string that is not valid text in an encoding convertible to UTF-8

### Changed

- Invalid configuration now raises `ArgumentError`. Check these settings before upgrading.
  - the prefix and separator must be non-empty strings, and they and the alphabet must be convertible to UTF-8
  - the alphabet must have at least two distinct characters (a smaller one made `SecureRandom.alphanumeric` loop forever)
  - the alphabet must not be able to spell the separator, alone or by overlapping its end (e.g. alphabet `"_ab"` with separator `"__"`). Previously a global alphabet containing the separator, or a separator changed after a model was declared, silently produced ids that `CoolId.locate` could not find
  - length and max_retries must be positive integers

## [0.2.5] - 2026-01-07

### Fixed

- duplicate prefix error when Rails reloads model classes in development mode

## [0.2.4] - 2025-12-18

### Fixed

- raise an error if a prefix is registered more than once

## [0.2.3] - 2025-05-29

### Fixed

- add a release script

## [0.2.2] - 2025-05-29

### Fixed

- support including separators in the prefix

## [0.2.1] - 2025-01-09

### Fixed

- Generate up-to-date Gemfile.lock

## [0.2.0] - 2025-01-09

### Changed

- Drop nanoid dependency, switch to SecureRandom from stdlib

## [0.1.9] - 2024-08-16

### Added

- Initial release

[Unreleased]: https://github.com/schpet/cool_id/compare/v0.3.0...HEAD
[0.3.0]: https://github.com/schpet/cool_id/compare/v0.2.5...v0.3.0
[0.2.5]: https://github.com/schpet/cool_id/compare/v0.2.4...v0.2.5
[0.2.4]: https://github.com/schpet/cool_id/compare/v0.2.3...v0.2.4
[0.2.3]: https://github.com/schpet/cool_id/compare/v0.2.2...v0.2.3
[0.2.2]: https://github.com/schpet/cool_id/compare/v0.2.1...v0.2.2
[0.2.1]: https://github.com/schpet/cool_id/compare/v0.2.0...v0.2.1
[0.2.0]: https://github.com/schpet/cool_id/compare/v0.1.9...v0.2.0
[0.1.9]: https://github.com/schpet/cool_id/releases/tag/v0.1.9
