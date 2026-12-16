# Releasing cool_id

Publishing a stable [GitHub release](https://github.com/schpet/cool_id/releases/new) starts the RubyGems upload. Pushing a tag alone, saving a draft or publishing a prerelease leaves RubyGems unchanged.

## One-time setup

1. In [GitHub environments](https://github.com/schpet/cool_id/settings/environments), create `release`. Under **Deployment branches and tags**, choose **Selected branches and tags** and add a **Tag** rule for `v*`. Add `schpet` as a required reviewer and leave **Prevent self-review** unchecked so the maintainer can approve their own releases.
2. As an owner of [cool_id on RubyGems](https://rubygems.org/gems/cool_id), open **Trusted publishers** and choose **Create**. Enter owner `schpet`, repository `cool_id`, workflow filename `release.yml` and environment `release`. Leave the reusable workflow fields blank. The publishing job runs directly in `release.yml`.

[Trusted Publishing](https://guides.rubygems.org/trusted-publishing/) uses short-lived credentials from GitHub Actions. No RubyGems API key is needed.

## Each release

1. Update the Unreleased section in `CHANGELOG.md`. Run `changelog release minor` (or choose the appropriate bump), then `just prepare-release`. Review the changelog, `lib/cool_id/version.rb` and `Gemfile.lock` together and merge them into `main`.
2. Draft a GitHub release. Create the tag `vX.Y.Z` at the reviewed commit on `main`, matching `CoolId::VERSION`. Copy the changelog entry into the release notes and click **Publish release**.
3. Check [Publish to RubyGems](https://github.com/schpet/cool_id/actions/workflows/release.yml). The rubyfmt check and both Ruby test jobs must pass before publication. Review the tagged commit and approve the environment, then verify the version on RubyGems.

If publication fails, check RubyGems before retrying. If the version is missing and the tagged code is correct, fix any configuration issue and rerun the failed jobs. Reruns use the original commit. If the code or workflow needs a fix, merge it and cut a new patch release.
