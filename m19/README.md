# M19 · Services, Ingress, ConfigMaps and Secrets

You run the portal twice, as a test system and as production: the same file, other settings, each with its own address, and no password in any file.

> **Ticket LB-119** · from: Information security
>
> "One address per environment, and no passwords in the YAML."
>
> **Done when:** `dev.portal.localhost` and `portal.localhost` show two separate portals, and the password is only in a Secret (Exercises 1 and 3).

**Time:** about 75 minutes (Exercise 1: 25 min, Exercise 2: 15 min, Exercise 3: 20 min, break-fix: 15 min).

**You need:** `lab start m19` provides the cluster with the portal images, and two empty namespaces, `bank-dev` and `bank-prod`.

## Before you start

```bash
lab update
lab start m19
cd ~/lab/work/m19
```

## Exercise 1: The same file, other settings

**1.1 What differs?**

```bash
diff dev/config.yaml prod/config.yaml
grep -A 10 'envFrom' portal.yaml
```

**Expected:** only the name of the environment and the size of the pool. `portal.yaml` contains none of it. It says **where** to look: in `portal-config` and `portal-db`.

**1.2 The password becomes a Secret,** from the file that only you can read. It's never typed and never in a YAML file:

```bash
for ns in bank-dev bank-prod; do
  kubectl -n $ns create secret generic portal-db --from-env-file=$HOME/.config/lab/portal-db.env
  kubectl -n $ns create configmap db-init --from-file=$HOME/lab/work/app/portal/sql/schema.sql
done
kubectl -n bank-prod describe secret portal-db | tail -n 2
```

**Expected:** `PORTAL_DB_PASSWORD:  24 bytes`. `describe` doesn't show the content.

**1.3 How secret is it?**

```bash
kubectl -n bank-prod get secret portal-db -o jsonpath='{.data.PORTAL_DB_PASSWORD}' | base64 -d | wc -c
```

**Expected:** `24`: there it is, readable for everybody who may read Secrets in this namespace. Base64 is a way of writing, not a lock.

**In production:** decide with RBAC who may read Secrets, switch on encryption for etcd, and keep the originals in a vault.

**1.4 Both environments.**

```bash
for env in dev prod; do
  kubectl -n bank-$env apply -f db.yaml -f $env/config.yaml -f portal.yaml
done
for env in dev prod; do kubectl -n bank-$env rollout status deployment/portal --timeout=180s; done
kubectl get pods -A -l app=portal | awk '{print $1, $3, $4}'
```

**Expected:** four portal pods, two in each namespace. Namespaces are like departments: the same names, and nobody gets in each other's way.

## Exercise 2: A service

Pods come and go, and each one has another address. A **Service** is the name that stays.

**2.1 Who is behind it?**

```bash
kubectl config set-context --current --namespace=bank-prod
kubectl get service portal db
kubectl get endpointslices -l kubernetes.io/service-name=portal -o jsonpath='{range .items[*].endpoints[*]}{.addresses[0]} {.conditions.ready}{"\n"}{end}'
kubectl get pods -l app=portal -o jsonpath='{range .items[*]}{.status.podIP}{"\n"}{end}'
```

**Expected:** the addresses behind the service are the addresses of the pods. The service finds them by their **label**, `app: portal`, and takes only those that are **ready**.

**2.2 Names.** The network has a DNS server, as in Module 13:

```bash
kubectl exec deployment/portal -- curl -s --retry 5 --retry-connrefused http://portal/portal/health/live
kubectl exec deployment/portal -- curl -s --retry 5 --retry-connrefused http://portal.bank-dev/portal/api/info | jq -r .environment
```

**Expected:** `live`, then `dev`. The retries are there because a new service needs a second or two until every node knows it. `portal` is the one in your own namespace, `portal.bank-dev` the one next door. That this works may surprise you: namespaces separate names, not networks. For a wall, you need a `NetworkPolicy`.

**2.3 A pod that isn't ready gets no requests.**

```bash
ready() { kubectl get endpointslices -l kubernetes.io/service-name=portal -o json | jq '[.items[].endpoints[]? | select(.conditions.ready)] | length'; }
ready
kubectl scale deployment db --replicas=0
until [ "$(ready)" = 0 ]; do sleep 1; done; ready
kubectl get pods -l app=portal
kubectl scale deployment db --replicas=1
until [ "$(ready)" = 2 ]; do sleep 1; done; ready
```

**Expected:** `2`, `0`, pods with `0/1 Running` but **without a restart**, and then `2` again. The portals waited for their database. They got no customers meanwhile, and nobody killed them.

## Exercise 3: An address for customers

**3.1 One door, many houses.**

```
  browser ──► localhost:9080 ──► ingress-nginx ──┬─ Host: dev.portal.localhost ──► service portal, bank-dev
                                                 └─ Host: portal.localhost ──────► service portal, bank-prod
```

```bash
cat prod/ingress.yaml
kubectl -n bank-dev apply -f dev/ingress.yaml
kubectl -n bank-prod apply -f prod/ingress.yaml
for h in dev.portal.localhost portal.localhost; do
  until curl -sf -o /dev/null http://$h:9080/portal/health/ready; do sleep 1; done
  curl -s http://$h:9080/portal/api/info | jq -c '[.environment, .version, .database]'
done
```

**Expected:** `["dev","1.1","pool"]` and `["production","1.1","pool"]`. Open both in the browser of your VM too. This is Module 4 again: name-based virtual hosts, only that Kubernetes writes the nginx configuration.

**3.2 A name nobody knows.**

```bash
curl -s -o /dev/null -w '%{http_code}\n' http://unknown.localhost:9080/portal/
```

**Expected:** `404`, from the ingress controller, not from the portal.

**3.3 Change a setting.**

```bash
kubectl patch configmap portal-config --type merge -p '{"data":{"PORTAL_ENV":"production (month-end)"}}'
sleep 3
curl -s http://portal.localhost:9080/portal/api/info | jq -r .environment
kubectl rollout restart deployment/portal
kubectl rollout status deployment/portal
until curl -s http://portal.localhost:9080/portal/api/info | jq -r .environment | grep month-end; do sleep 1; done
```

**Expected:** first still `production`, and after the restart `production (month-end)`. Environment variables are read once, when a container starts. The restart runs like a release: one by one, without a break.

**3.4 Is there really no password in the YAML?**

```bash
PW=$(sed -n 's/^PORTAL_DB_PASSWORD=//p' ~/.config/lab/portal-db.env)
grep -r "$PW" . | wc -l
kubectl get deployment portal -o yaml | grep -c "$PW"
```

**Expected:** `0` and `0`.

**The ticket is closed:** two environments, two addresses, one file, and the password in one place.

**Good to know:** the controller `ingress-nginx` is no longer developed since March 2026. For new platforms, look at the **Gateway API** and the controllers that support it. The idea stays the same: host and path lead to a service.

## Break-fix challenge (15 minutes)

The weekend team changed production with one big file:

```bash
kubectl -n bank-prod delete deployment/portal service/portal ingress/portal > /dev/null
cat broken/prod.yaml
kubectl -n bank-prod apply -f broken/prod.yaml
./check.sh
```

There are **three** faults. Done when `./check.sh` reports no open points.

<details>
<summary>Solution</summary>

1. **`CreateContainerConfigError`:** `kubectl describe pod` says `couldn't find key DB_PASSWORD in Secret`. The key is `PORTAL_DB_PASSWORD`.
2. **The service finds 0 addresses:** its selector is `app: portal-web`, and the pods have the label `app: portal`. Kubernetes doesn't report it as an error.
3. **HTTP 404, although everything is ready:** the ingress has a rule for `portal.bank.localhost`, and customers ask for `portal.localhost`. `kubectl get ingress` shows it. Remember: 404 means that nginx has no rule for this name; 503 means that there is a rule, but nobody behind it.

```bash
sed -i 's/key: DB_PASSWORD/key: PORTAL_DB_PASSWORD/' broken/prod.yaml
kubectl -n bank-prod apply -f broken/prod.yaml > /dev/null; ./check.sh
sed -i 's/app: portal-web/app: portal/' broken/prod.yaml
kubectl -n bank-prod apply -f broken/prod.yaml > /dev/null; ./check.sh
sed -i 's/portal.bank.localhost/portal.localhost/' broken/prod.yaml
kubectl -n bank-prod apply -f broken/prod.yaml > /dev/null; ./check.sh
```

</details>

## Clean up

```bash
kubectl config set-context --current --namespace=default
kubectl delete namespace bank-dev
```

Production stays: in Module 20 it goes live.

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| HTTP 503 from nginx | the service has no ready pods | 2.1, then `kubectl describe ingress portal` |
| HTTP 404 from nginx | host or path isn't in any ingress | `kubectl get ingress -A` |
| `already exists` | from an earlier try | `lab start m19` |
| the browser doesn't find `portal.localhost` | you are not on the VM | use the browser in the VM's desktop |

**Next:** Module 20, the go-live: "Database with real storage, the portal scales at month-end, and three things will break: fix them."
