# CLAUDE.md

Instructions for Claude Code working in this repository.

## What this is

The **desired state** of the `order-platform` application. Argo CD reads this
repository and makes the cluster match it. Nobody deploys by hand, and nothing
here is applied with `kubectl apply` outside of a bootstrap.

The application code lives in a sibling repository, `order-platform`. Read its
`CLAUDE.md` first — it carries the project-wide rules.

## Direction of writes

```
order-platform CI  ──writes image tag──▶  this repo  ──read by──▶  Argo CD
```

The CI pipeline is the only automated writer, and it only ever changes an image
tag in `values-dev.yaml`. Never add a step that makes this repo trigger the
application pipeline — that closes a loop with no exit.

## Rules

- **Image tags are `<branch>-<short-sha>`.** Never `latest`. An unpinnable tag
  makes a commit here a dishonest record of what is running, which is the one
  thing this repository exists to be honest about.
- **`order-dev` auto-syncs. `order-prod` does not.** Promotion is a pull request
  copying the tag from `values-dev.yaml` into `values-prod.yaml`, merged, then
  synced by hand in Argo CD. That manual step is the release gate — do not
  automate it away.
- **One chart, three workloads** (`order-api`, `order-web`, `postgres`).
  Environment differences belong in `values-dev.yaml` / `values-prod.yaml`, not
  in template conditionals that multiply.
- **No secrets in this repository, ever.** It is a public record of desired
  state. Secrets come from the cluster, not from Git.
- **The `AppProject` allow-lists stay narrow.** An Argo CD project that can
  deploy anything anywhere is not a boundary.

## Checking a change before committing

```powershell
helm lint charts/order-platform
helm template order-platform charts/order-platform -f charts/order-platform/values-dev.yaml
kubectl apply --dry-run=server -f argocd/
```

Render the template and read it. A chart that lints is not a chart that produces
what you meant.

## Layout

```
charts/order-platform/
  values.yaml         defaults
  values-dev.yaml     1 replica, debug logging       → auto-synced
  values-prod.yaml    2 replicas, HPA, tight limits  → manual sync
  templates/          deployments, services, postgres, ingress, HPA, probes
argocd/
  project.yaml        AppProject with source/destination allow-lists
  app-dev.yaml        automated sync + self-heal
  app-prod.yaml       manual sync
```

## Rules the templates encode, which are easy to undo by accident

- **The `order-api` and `order-web` Services are NOT release-prefixed.** The web
  image hard-codes `upstream order-api` in its nginx config, and nginx resolves
  upstream names at start-up — an unresolvable name exits the process rather
  than returning 502. Renaming these Services crash-loops the web pod.
- **`replicas` is always set, even under the HPA.** A Deployment with no
  `replicas` defaults to one, so omitting it undersizes the first rollout.
  `app-prod.yaml` ignores the field afterwards so Argo CD does not fight the
  autoscaler. Both halves are required; either alone is a bug.
- **`ignoreDifferences` names are the *rendered* names, and they fail silently.**
  Deployments are release-prefixed (`order-platform-prod-api`); the Services and
  the database Secret are not. An entry naming a resource that does not exist
  produces no warning and no error — it ignores nothing, and the omission only
  surfaces the first time the field it was meant to cover actually drifts.
  Check any new entry against `kubectl get <kind> -n <namespace>`, not against
  the template.
- **Kubernetes probes carry no `host:` field.** The kubelet dials the pod from
  outside, so `host: 127.0.0.1` points it at the node's loopback. That value
  belongs only in the Compose healthcheck, which runs inside the container.
- **Numeric `runAsUser`.** `runAsNonRoot: true` refuses any image whose USER is
  a name, because a name cannot be proven non-root.
- **`api.env.springProfiles` controls the demo seed data.** `dev` loads
  `classpath:db/seed`; prod is deliberately empty. An empty catalogue in prod is
  the correct result, not a broken deployment.
- **The database Secret is generated once and preserved with `lookup`.**
  Regenerating it on upgrade hands the application a password the database never
  adopted. Both Applications carry an `ignoreDifferences` entry for it.

## Checking a change

```powershell
helm lint charts/order-platform -f charts/order-platform/values-dev.yaml
helm template order-platform-dev charts/order-platform -f charts/order-platform/values-dev.yaml -n order-dev

# Deploy it for real through the local GitOps loop
pwsh ../order-platform/scripts/gitops-local.ps1 -SkipImages
pwsh ../order-platform/scripts/smoke-test.ps1 -BaseUrl http://order-dev.127.0.0.1.nip.io:8080
```

Every one of the rules above came from a deployment that failed after the chart
had already linted, rendered, and passed `kubectl apply --dry-run=server`.
Rendering is not verification.

## Status

Phases 4 and 5 complete. Deployed on kind: `order-dev` auto-synced and Healthy,
`order-prod` promoted by manual sync with 2 replicas, HPA, and a PDB.

Both behaviours are now demonstrated by `scripts/demo.ps1` in the application
repository — step 5 scales a Deployment out of band and waits for self-heal to
revert it, step 6 reads `spec.syncPolicy.automated` off both Applications to
show the prod gate is a real absence rather than a convention. If a change here
would break either step, that is a signal about the change, not about the
script.
