# PaneFlip repository

One repository, one folder per platform. All current work is in `macos/`.

- Platform code stays inside its platform folder; never share source files between platforms.
- `website/` is the project's web page (plain HTML, no build). The Website workflow publishes it to GitHub Pages when a change to it
  lands on `main`; `docs/` holds only the images the README uses.
- The macOS rules are mandatory for anything under `macos/`:

@macos/CLAUDE.md

## Commits

- Never add a `Co-Authored-By` line, a "Generated with" line or any other AI attribution to a commit message,
  pull request description or file header.
- Commit or push only when the owner asks for it.
- Do not put the names of other applications (the owner's other apps, apps studied for reference, apps used
  as examples) in code, comments, tests, docs or commit messages. Use neutral names.

## Changes: edit on main, test, owner tests, owner approves the texts, issue, branch, pull request

Every change to the repository (a bug, an enhancement, documentation: no difference) goes through this flow.

1. **Edit on `main`, locally.** Make the change in the working tree of `main`. Never commit on `main`.
2. **Test it.** Run the tests that fit the change on this machine: `swift test` (`PaneFlipCoreTests`) and
   `xcodebuild … test` (`PaneFlipTests`).
3. **The owner tests it** on their own machine. Nothing is opened, committed, pushed or merged before the owner
   has tested the change and said it is fine.
4. **Texts and approval, once the owner's test is clean.** No issue is opened yet. Write the full texts (issue
   titles, bodies and labels, branch name, commit message, pull request title and description) and show them to
   the owner. Only the owner's approval opens the next steps. A changed text goes through the same approval again.
5. **Issues, after the approval.** Open one issue, or several when the requested changes are
   separate. Each is assigned to the owner and has every label that fits: `bug` for a defect, `enhancement` for a
   feature, `documentation` for docs and rules (several when it is more than one, for example `enhancement` and
   `documentation`). Use neutral wording (see Commits).
   The release notes list the issues a release closed (by their titles, without the documentation-only ones), so write each
   title for the person who uses the app: what is new, what changed or what was wrong.
   The issue of the big new feature of a release, the one that raises the second number of the version (1.1, 1.2, 1.3: a release
   without such a feature raises the third), also gets the `highlight` label: the release notes put it first, under "Highlight",
   with the first paragraph of its description, so that paragraph says in plain words what the feature does for the person who uses it.
   An issue that the users of the app do not see (the workflow, rules, documentation, CI, release tooling) also gets the `internal`
   label, which keeps it out of the release notes.
6. **Branch, commit, pull request.** Move the changes, still uncommitted, to a new branch from `main`:
   `issue-<number>` for one issue, `issue-<number1>-<number2>-<number3>` for several
   (`git switch -c …`). Commit (with the approved message), push and open the pull request to `main`
   with the same assignee and labels as its issue(s). Its description has one `Closes #<number>` line per issue,
   which links it under each issue's Development section and closes them on merge; with several issues it also
   says why they travel together.
7. **Merge at once.** No workflow runs for a pull request, so a pull request the owner opened is squash-merged
   right after opening and its branch deleted. A pull request opened by anyone else needs the owner's review (code
   owner, `.github/CODEOWNERS`) and is not merged without it. When it has merged: pull `main`, delete the local
   branch, report.
8. **Releases are started by hand, from `main`.** Raise `MARKETING_VERSION` in `macos/project.yml` through the flow
   above (an `internal` issue; the pull request has the `release` label, which keeps it out of the notes), then, on
   the merged `main`, push the tag: `git tag v<version> && git push origin v<version>`. The tag starts the Release
   workflow (tests, build, signing, publishing, the cask, which also carries the release notes in its caveats and the commit of the tap); as a push event it shows its green tick next to the commit
   on the repository page. Check the run before reporting.

Commit and push only when the owner asks. A change to these rules goes through the same flow with its own issue.
