# secrets/ (gitignored)

Real secret values live here, one `<app>.env` file per app. Everything in this
folder except this README is ignored by git.

- Create a file from an app's template: `make secrets-init APP=backstage`
- Push it into the cluster: done automatically by `make up`, or by hand with
  `./scripts/secrets-apply.sh backstage backstage`
