# Maintaining pull requests

## Merge changes

Use `develop` as the default branch for daily work and incoming pull requests. When the changes on `develop` are ready, [open a pull request from develop to main](https://github.com/mahanpyk/farsi_speech_to_text/compare/main...develop?expand=1). Review the full diff, resolve conversations and wait for **Required checks**. Prefer a merge commit for this step so Git keeps the shared history for the next promotion. Keep `develop` after the merge.

## Run the checks

Use the Flutter version and commands in the [contributor guide](../CONTRIBUTING.md) for local feedback. The [CI workflow](../.github/workflows/ci.yml) runs on pull requests targeting either `develop` or `main` and on pushes to both branches. It checks changed Dart formatting, analyzes and tests the package and example, reports line coverage, audits the workflow, and verifies the supported Flutter versions and example builds. It reports the aggregate result as **Required checks**. Keep that job name stable and unique so GitHub can associate it with the protection rule for `main`.

For a pull request from a fork, look for its checks in the base repository. GitHub may ask a maintainer to approve the workflow run, especially for first-time contributors. Review proposed workflow changes before approving the run. Approving a run and approving the pull request are separate actions. The PR workflow uses a read-only token and public dependencies, which also allows Dependabot PRs to run it. [GitHub Actions pull request events](https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows#pull_request)

## Protect main

The **Protect main** ruleset targets `refs/heads/main` explicitly. It blocks deletion, force pushes and direct pushes. Pull requests must pass **Required checks** from GitHub Actions and resolve all review threads. The ruleset allows a sole maintainer to merge without a second approval.

To restore these settings, import [main.json](../.github/rulesets/main.json) under **Settings → Rulesets**. The template starts disabled. Verify the branch and check source, then switch enforcement to **Active**. If an independent reviewer is available, you can increase the required approval count.

If **Required checks** is waiting for a status, check that the workflow ran for the current PR commit and that any fork approval is complete. Compare the check name and source with the imported rule. [Troubleshooting required status checks](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/troubleshooting-rules)

## Optionally install CodeRabbit

A repository admin can connect the repository using the CodeRabbit GitHub App and grant it access to this repository. The [repository config](../.coderabbit.yaml) enables advisory review comments on ready PRs once the app is installed and applies the [project review guidelines](review-guidelines.md). CodeRabbit's automatic approvals and status publishing are disabled. Leave **Required checks** as the CI gate and have a maintainer review the change and resolve review conversations before merging. [CodeRabbit setup](https://docs.coderabbit.ai/getting-started/quickstart)

## Review dependency updates

[Dependabot](../.github/dependabot.yml) checks Pub dependencies in the package and example and action references in GitHub workflows weekly, with a seven-day cooldown for version updates. The config takes effect on the default branch. A fork needs its own explicit opt-in if its owner wants dependency update PRs there. The CodeRabbit GitHub App and repository ruleset can be set up independently. [Dependabot configuration](https://docs.github.com/en/code-security/how-tos/secure-your-supply-chain/secure-your-dependencies/configure-version-updates)

Review dependency PRs like other changes. For updates to TinyASR, verify the format and loading of the pinned Persian model and VAD, including the Web worker, with a real Persian sample before merging.
