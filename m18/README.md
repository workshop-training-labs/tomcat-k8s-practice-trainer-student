# M18 · Workloads: Deployments, rolling updates, probes

You run the portal on Kubernetes. It is restarted when it hangs, and replaced by a new version while customers keep working.

> **Ticket LB-118** · from: Operations
>
> "When the portal hangs, restart it by itself; when we release, no downtime."
>
> **Done when:** a hanging portal is restarted without you (Exercise 2), and a release runs without a single error (Exercise 3).

**Time:** about 75 minutes (Exercise 1: 15 min, Exercise 2: 15 min, Exercise 3: 30 min, break-fix: 15 min). This is the third capstone of the course.

**You need:** `lab start m18` provides the cluster, the images `portal:1.0-slim` and `portal:1.1-slim`, and an empty namespace `bank`.

## Before you start

```bash
lab update
lab start m18
cd ~/lab/work/m18
```

## Exercise 1: The portal as a Deployment

**1.1 Read it.**

```bash
cat portal.yaml
```

| In the file | You know it as |
|---|---|
| `replicas: 2` | the two nodes of Module 8 |
| `resources` | `--memory`, `--cpus` (Module 9) |
| `securityContext` | `--read-only`, `--cap-drop all` (Module 16) |
| `emptyDir` | `--tmpfs` (Module 16) |
| the three probes | `HEALTHCHECK`, but each with its own consequence |

**1.2 Start it.**

```bash
kubectl apply -f portal.yaml
kubectl rollout status deployment/portal
kubectl get pods -o wide | awk '{print $1, $2, $3, $7}'
```

**Expected:** two pods, `1/1 Running`, one on each worker.

The image was already in the cluster. Where did it come from? The nodes of this small cluster can't reach your registry on `localhost:5001`, so `lab start` copied it in. On a real cluster, the nodes pull from the registry.

**1.3 Look at it.**

```bash
kubectl port-forward deployment/portal 8091:8080 > /dev/null 2>&1 &
until curl -sf http://localhost:8091/portal/health/live; do sleep 0.5; done
curl -s http://localhost:8091/portal/api/info | jq -c '[.version, .environment, .node]'
kill %1
```

**Expected:** `live`, then `["1.0","production","portal-..."]`. `port-forward` is a tunnel for you, for a look inside. Customers get a real address in Module 19.

## Exercise 2: It hangs

**2.1 Use up all its threads.** In our image, Tomcat has 100 of them (`maxThreads`, Module 2). One pod gets 300 requests that each take a minute:

```bash
POD=$(kubectl get pod -l app=portal -o name | head -n 1)
kubectl exec $POD -- curl -s -Z --parallel-max 300 -o /dev/null "http://localhost:8080/portal/slow?ms=60000&n=[1-300]" < /dev/null > /dev/null 2>&1 &
until kubectl get $POD -o jsonpath='{.status.containerStatuses[0].restartCount}' | grep -q '^1'; do sleep 1; done
kubectl events --for $POD | grep -E 'Unhealthy|Killing' | cut -c1-140
kubectl rollout status deployment/portal
kubectl get pods
```

**Expected:** within one to two minutes: `Liveness probe failed`, `will be restarted`, and then `RESTARTS 1` for this pod. Nobody was called.

**2.2 What about the customers?** While one pod hung, its **readiness** probe failed as well, so it got no new requests. The other one did the work.

| Probe | Question | If it fails |
|---|---|---|
| startup | has it started? | wait, and at some point restart |
| liveness | is it alive? | **restart** the container |
| readiness | can it work now? | **no requests**, but no restart |

**Why it matters:** never ask the database in a liveness probe. If the database is down for a minute, Kubernetes would restart every portal, again and again, and nothing would get better. That's why the portal has two addresses, `live` and `ready`.

## Exercise 3: A release while customers work

**3.1 A customer who never sleeps.**

```bash
cat ask.sh
kubectl run ask --image=docker.io/library/busybox:latest --image-pull-policy=IfNotPresent -- sleep infinity
kubectl wait --for=condition=Ready pod/ask --timeout=60s
./ask.sh 5
```

**Expected:** some dozens of `version 1.0`, and no `error`.

**3.2 Bring the new version into the cluster.**

```bash
podman save -q -o /tmp/portal-1.1.tar localhost:5001/portal/portal:1.1-slim
kind load image-archive /tmp/portal-1.1.tar --name lab 2> /dev/null
rm /tmp/portal-1.1.tar
podman exec lab-worker crictl images 2> /dev/null | grep portal | awk '{print $2}'
```

**Expected:** `1.0-slim` and `1.1-slim`.

**3.3 Release.** Change the file, apply it, and let the customer ask all the time:

```bash
sed -i 's/portal:1.0-slim/portal:1.1-slim/' portal.yaml
./ask.sh 40 > during.txt &
sleep 2
kubectl apply -f portal.yaml
kubectl rollout status deployment/portal
wait
cat during.txt
```

**Expected:** `version 1.0`, `version 1.1`, and **no line with `error`**.

```
  time ──►
  pod A  1.0 ████████████████▌ stop
  pod B  1.0 ██████████████████████████▌ stop
  pod C  1.1        start ░░░███████████████████████
  pod D  1.1                  start ░░░█████████████
                          ░ = not ready yet: no requests
```

**3.4 A bad release.** Version 1.2 doesn't exist:

```bash
kubectl set image deployment/portal portal=localhost:5001/portal/portal:1.2-slim
kubectl rollout status deployment/portal --timeout=15s
kubectl get pods -l app=portal
./ask.sh 5
```

**Expected:** `timed out waiting`, one pod with `ErrImagePull` or `ImagePullBackOff`, and the customer still gets only `version 1.1`. Because of `maxUnavailable: 0`, no old pod goes before a new one is ready.

**3.5 Back.**

```bash
kubectl rollout undo deployment/portal
kubectl rollout status deployment/portal
kubectl rollout history deployment/portal
./ask.sh 3
```

**Expected:** `successfully rolled out`, a list of revisions, and `version 1.1`. The warning reminds you that the cluster has changed and your file hasn't: after an emergency, bring the file up to date too.

**The ticket is closed:** a hanging portal restarts itself, a release costs no request, and a bad one can't hurt anybody.

## Break-fix challenge (15 minutes)

Another team deploys the portal with its own file:

```bash
kubectl delete -f portal.yaml > /dev/null
kubectl apply -f broken/portal.yaml
kubectl rollout status deployment/portal --timeout=30s
kubectl get pods -l app=portal
```

There are **three** faults. Done when `kubectl get deployment portal` shows `2/2` and no pod restarts any more.

<details>
<summary>Solution</summary>

1. **`OOMKilled` or a restart right after the start:** the memory limit is 48 Mi. Java and Tomcat need more: 512 Mi, with a request of 256 Mi.
2. **`Liveness probe failed: ... 404`**, and a restart every 15 seconds: the path is `/health/live`, but the portal is at `/portal/health/live`.
3. **`Readiness probe failed: ... connection refused`**, `0/1` for ever: port 8081 instead of 8080.

```bash
kubectl describe pod -l app=portal | grep -m 1 -E 'OOMKilled|Exit Code'
sed -i 's/memory: 48Mi}  /memory: 512Mi} /; s/memory: 48Mi}     #/memory: 256Mi}    #/' broken/portal.yaml
kubectl apply -f broken/portal.yaml
until kubectl events | grep -m 1 -o 'Liveness probe failed.*404'; do sleep 1; done
sed -i 's#path: /health/live#path: /portal/health/live#' broken/portal.yaml
kubectl apply -f broken/portal.yaml
until kubectl events | grep -m 1 -o 'Readiness probe failed.*8081.*refused'; do sleep 1; done
sed -i 's/port: 8081/port: 8080/' broken/portal.yaml
kubectl apply -f broken/portal.yaml
kubectl rollout status deployment/portal --timeout=120s
kubectl get deployment portal
```

</details>

## Clean up

```bash
kubectl config set-context --current --namespace=default
kubectl delete namespace bank
```

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `ErrImagePull` for `portal:1.1-slim` | the image isn't in the cluster | 3.2 again |
| `container has runAsNonRoot and image has non-numeric user` | `USER` in the image is a name | use a number (Module 11) |
| `error` lines in `during.txt` | the pod stops before the last requests arrive | is `preStop` in the file? |
| `bind: address already in use` with `port-forward` | an old one still runs | `pkill -f port-forward` |

**Next:** Module 19. Information security: "One address per environment, and no passwords in the YAML."
