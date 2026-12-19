# tenants/

Namespaces for workloads that live in **other repos** (application teams, tooling), created by the
platform so every one has a quota and default limits. Deployed by the Argo CD app `tenants`
(`argocd-apps/dev/tenants.yaml`, project `platform`).

| Prefix | Argo CD project | For |
|---|---|---|
| `app-<name>` | `apps` | services from the apps repo |
| `tools-<name>` | `tools` | tooling such as MCP servers |

Add a namespace: copy `app-demo.yaml`, rename it, adjust the numbers, push.
Apps in project `apps`/`tools` cannot create namespaces or change these quotas themselves.
