# M20 · Storage, autoscaling and the troubleshooting clinic

The last module, and the go-live. The database gets a disk, the portal grows under load, and then things break, as they do on a Friday.

> **Ticket LB-120** · from: everyone
>
> "Database with real storage, the portal scales at month-end, and three things will break: fix them."
>
> **Done when:** `./check.sh` shows no open points after the clinic (Exercise 3). Then you go live.

**Time:** about 75 minutes (Exercise 1: 20 min, Exercise 2: 20 min, Exercise 3: 35 min). After that: the showcase, 45 minutes.

**You need:** `lab start m20` provides the portal in `bank-prod`, as at the end of Module 19.

## Before you start

```bash
lab update
lab start m20
cd ~/lab/work/m20
WAIT=10 ./check.sh
```

**Expected:** some points are still open: no disk, no autoscaler.

## Exercise 1: A disk for the database

**1.1 The problem, once more.** Module 14 again, now on Kubernetes:

```bash
kubectl exec deployment/db -- psql -U portal -qc "CREATE TABLE proof (note text)" -c "INSERT INTO proof VALUES ('kept')"
kubectl delete pod -l app=db
kubectl rollout status deployment/db
kubectl exec deployment/db -- psql -U portal -tAc 'SELECT note FROM proof'
```

**Expected:** `relation "proof" does not exist`. A new pod, an empty database.

**1.2 A StatefulSet with a claim.**

```bash
diff ../../course/m19/db.yaml db.yaml | grep '^>' | tail -n 10
kubectl delete deployment db
kubectl apply -f db.yaml
kubectl rollout status statefulset/db
kubectl get pod -l app=db
kubectl get pvc
```

**Expected:** the pod is called `db-0`, and the claim `data-db-0` is `Bound`.

```
  StatefulSet db ──► pod db-0 ──► claim data-db-0 ──► volume (1 GB)
                     comes back    "I need 1 GB"       stays
                     with the      stays
                     same name
```

**1.3 The proof.**

```bash
kubectl exec db-0 -- psql -U portal -qc "CREATE TABLE proof (note text)" -c "INSERT INTO proof VALUES ('kept')"
kubectl delete pod db-0
kubectl rollout status statefulset/db
kubectl exec db-0 -- psql -U portal -tAc 'SELECT note FROM proof'
kubectl exec db-0 -- pg_dump -U portal -Fc portal > portal.dump && ls -lh portal.dump | awk '{print $5}'
```

**Expected:** `kept`, and a backup of about 12 KB. The same command as in Module 14: a disk is still not a backup.

**Why it matters:** for one PostgreSQL this is enough to understand the idea. For a bank's production you'd take an **operator** that handles replicas, backups and upgrades, or a managed database outside the cluster. Ask your DBAs, they have an opinion.

## Exercise 2: Month-end

**2.1 What does the portal use?**

```bash
kubectl apply -f hpa.yaml
until kubectl get hpa portal --no-headers | grep -qE 'cpu: [0-9]+%'; do sleep 2; done
kubectl get hpa portal
```

**Expected:** a few percent of 50%, and 2 replicas. 100% is what the pod has **reserved** (`requests: cpu: 100m`), not a whole CPU. Without `requests`, the autoscaler can't count.

**2.2 Everybody wants a statement.**

```bash
./load.sh 60 &
until [ "$(kubectl get deployment portal -o jsonpath='{.status.readyReplicas}')" -ge 4 ]; do sleep 2; done
kubectl get hpa portal
kubectl get pods -l app=portal
wait
```

**Expected:** more than 50%, and within about half a minute 4 or 5 portals. The percentage is an average that arrives with a delay, so yours can be anything from 60% to over 900%.

**2.3 And when it's quiet again.**

```bash
until [ "$(kubectl get hpa portal -o jsonpath='{.status.desiredReplicas}')" = 2 ]; do sleep 3; done
kubectl describe hpa portal | grep -E 'SuccessfulRescale' | cut -c1-140
```

**Expected:** after one to two minutes, back to 2. Up fast, down slowly: otherwise it would jump up and down with every wave.

**Ask yourself:** the portal has a pool of 10 connections (Module 7). Five portals make 50. How many does your database allow? Scaling the front moves the queue to the back.

## Exercise 3: The clinic

**3.1 Your method.** Always in this order, from the outside to the inside:

| Step | Command | You learn |
|---|---|---|
| 1 | `curl` the address | what the customer sees |
| 2 | `kubectl get pods,deploy,sts` | what isn't `Running` or `Ready` |
| 3 | `kubectl describe pod ...` | why: the events at the end |
| 4 | `kubectl logs ...` | what the application says |
| 5 | `kubectl get endpointslices` | who gets requests |

Before you start, everything should be fine:

```bash
kubectl rollout status deployment/portal
./check.sh
```

**Expected:** `open points: 0 of 7`.

**3.2 First call.**

```bash
clinic/break.sh 1
WAIT=8 ./check.sh
```

Find it, repair it, run `./check.sh` again.

<details>
<summary>Solution 1</summary>

`curl` says 503: no portal is ready. The portals run, but `0/1`. `kubectl logs` and `/health/ready` say that the database doesn't answer, and `kubectl get sts` shows `db 0/0`: somebody scaled the database to zero.

```bash
kubectl get deploy,sts
kubectl scale statefulset db --replicas=1
kubectl rollout status statefulset/db
kubectl rollout status deployment/portal
./check.sh
```

The data is still there: the claim stayed.

</details>

**3.3 Second call.**

```bash
clinic/break.sh 2
WAIT=8 ./check.sh
```

<details>
<summary>Solution 2</summary>

Customers are fine, but the new version isn't coming. `kubectl get pods` shows `ErrImagePull` or `ImagePullBackOff`: version `1.2-slim` was never built. The old pods stay because of `maxUnavailable: 0`.

```bash
until kubectl get pods -l app=portal | grep -m 1 -oE 'ErrImagePull|ImagePullBackOff'; do sleep 1; done
kubectl rollout undo deployment/portal
kubectl rollout status deployment/portal
./check.sh
```

</details>

**3.4 Third call.**

```bash
clinic/break.sh 3
WAIT=15 ./check.sh
```

<details>
<summary>Solution 3</summary>

The new pods stay `0/1`. They have the new password, but the **database** still has the old one: `password authentication failed`. A Secret only tells the portal; nobody told PostgreSQL (Module 14: the variable counts only for an empty volume).

```bash
until kubectl get events --field-selector reason=Unhealthy | grep -q 'HTTP probe failed with statuscode: 503'; do sleep 1; done
kubectl logs db-0 --tail=20 | grep -m 1 -o 'password authentication failed for user "portal"'
NEW=$(kubectl get secret portal-db -o jsonpath='{.data.PORTAL_DB_PASSWORD}' | base64 -d)
echo "ALTER USER portal PASSWORD '$NEW'" | kubectl exec -i db-0 -- psql -q -U portal
kubectl rollout status deployment/portal
./check.sh
```

Next quarter: first the database, then the Secret, then `rollout restart`.

</details>

## Go-live: the showcase (45 minutes)

Friday, 16:00. The portal is at `http://portal.localhost:9080/portal/`. Each of you shows it for two or three minutes. Choose one:

- Delete a portal pod while `curl` is asking. Who notices?
- Release another version, and take it back.
- Delete `db-0`, and show that the accounts are still there.
- Show one fault of the week that you won't forget, and the command that found it.

**The ticket is closed. The old servers may go at year-end.**

| Monday | Tuesday | Wednesday | Thursday | Friday |
|---|---|---|---|---|
| a Tomcat by hand | hardened, measured, balanced | in a box | the whole stack | on a platform that repairs itself |

## Clean up

Nothing: it's live. When you don't need it any more:

```bash
kubectl config set-context --current --namespace=default
kubectl delete namespace bank-prod
```

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `cpu: <unknown>/50%` | the metrics need a minute | wait; `kubectl top pods` |
| `db-0` stays `Pending` | the claim has no volume | `kubectl describe pvc data-db-0` |
| you are lost in the clinic | everything broken at once | `lab start m20`, then Exercises 1.2 and 2.1 |

**This is the last module.** Your files stay in `~/lab/work`; copy what you want to keep.
