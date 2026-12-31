# From a change to a release

| Branch | What is in it |
|---|---|
| `main` | Only what has been released. Every version is one commit with a tag |
| `testing` | The next version while it is being built and tried out. Anything here can change or go away again |

1. **Build** on `testing`. The version in `project.yml` and its entry in `WhatsNew.swift` are those of the next release. Pictures of how it looked before are taken before the change.
2. **Try it out.** `zsh tools/pack.sh 0.45 test` puts `Loop-0.45-test.ipa` into Downloads. It gets no tag and no release, so nobody is offered an update.
3. **Fix or drop** what doesn't work, still on `testing`.
4. **Release**, once it has been tried on a real iPhone and approved:
   ```bash
   git checkout main && git merge --squash testing && git commit -m "Version 0.45: …"
   zsh tools/pack.sh 0.45
   git tag v0.45 && git push origin main v0.45
   python3 -I tools/release.py 0.45 --publish
   ```
5. **Start over:** delete `testing` and create it anew from `main`.

Before a release: the tests of all packages pass, no text lacks a translation (`python3 -I tools/words.py`), and [FEATURES.md](FEATURES.md), [COMPONENTS.md](COMPONENTS.md) and the README are up to date.
