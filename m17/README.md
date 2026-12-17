# M17 · Kubernetes architecture and the kind cluster

You create a cluster, find its parts, and watch it repair what you break.

> **Ticket LB-117** · from: the engagement lead
>
> "Our first Kubernetes cluster is up. Learn how it works before Friday afternoon."
>
> **Done when:** you can name the parts of the cluster, find them running, and show how it brings back what is lost (Exercises 1 and 3).

**Time:** about 60 minutes (Exercise 1: 15 min, Exercise 2: 15 min, Exercise 3: 20 min, break-fix: 10 min).

**You need:** about 3 GB of free memory. `lab start m17` stops everything from Days 1 to 4.

## Before you start

The cluster takes about 5 minutes. Start it **before** the slides:

```bash
lab update
lab start m17
lab cluster < /dev/null
cd ~/lab/work/m17
```

If you already have a cluster, the command leaves it alone. (`< /dev/null` answers its question with "no".)

## Exercise 1: What is a cluster?

**1.1 The nodes.**

```bash
kubectl get nodes
podman ps --format '{{.Names}}  {{.Image}}' | grep -o '^lab[a-z0-9-]*'
```

**Expected:** three nodes, `Ready`, and the same three names as Podman containers. **kind** means "Kubernetes in Docker": each "server" of this cluster is a container on your VM. Everything inside is real Kubernetes; only the servers are small.

**1.2 The parts.**

```bash
kubectl get pods -n kube-system --no-headers -o custom-columns=NAME:.metadata.name,NODE:.spec.nodeName | sort -k2
```

```
  control plane                                workers
 ┌──────────────────────────────────┐         ┌──────────────────────┐
 │  API server ◄── kubectl (you)    │ ◄────── │  kubelet, kube-proxy │
 │  etcd          (what we want)    │         │  your pods           │
 │  scheduler     (which node?)     │         ├──────────────────────┤
 │  controllers   (is it so?)       │ ◄────── │  kubelet, kube-proxy │
 └──────────────────────────────────┘         │  your pods           │
                                              └──────────────────────┘
```

| Part | Job | In a bank |
|---|---|---|
| API server | the only door; everybody talks to it | the counter |
| etcd | remembers what should be | the ledger |
| scheduler | chooses a node for each new pod | who gives out the desks |
| controller manager | compares "should be" with "is", and acts | the auditor who also repairs |
| kubelet | starts and watches the containers of its node | the branch manager |

**1.3 The one that isn't in the list.**

```bash
podman exec lab-worker systemctl is-active kubelet
podman exec lab-worker crictl ps --name kube-proxy -q | wc -l
```

**Expected:** `active` and `1`. The kubelet can't be a pod: somebody has to start the first one. It's a systemd service, like Tomcat in Module 1.

## Exercise 2: One pod

**2.1 Start it, look at it.**

```bash
kubectl create namespace play 2> /dev/null
kubectl config set-context --current --namespace=play
kubectl run hello --image=docker.io/library/nginx:stable
kubectl wait --for=condition=Ready pod/hello --timeout=60s
kubectl get pod hello -o wide | cut -c1-90
```

**Expected:** `1/1 Running`, an address from `10.244...`, and a worker node.

**2.2 What happened?**

```bash
kubectl events --for pod/hello | cut -c1-110
```

**Expected:** `Scheduled`, `Pulled`, `Created`, `Started`. The scheduler chose the node; the kubelet did the rest. This is the first place to look when something doesn't start.

**2.3 The commands you already know.**

```bash
kubectl logs hello | tail -n 2
kubectl exec hello -- nginx -v
```

| Podman | Kubernetes |
|---|---|
| `podman ps` | `kubectl get pods` |
| `podman logs` | `kubectl logs` |
| `podman exec` | `kubectl exec ... --` |
| `podman inspect` | `kubectl describe`, `kubectl get -o yaml` |
| `podman rm -f` | `kubectl delete pod` |

**2.4 Delete it.**

```bash
kubectl delete pod hello
kubectl get pods
```

**Expected:** `No resources found`. Nobody brings it back, because nobody had asked for it to be there **always**.

## Exercise 3: Say what you want

**3.1 Three, always.**

```bash
cat web.yaml
kubectl apply -f web.yaml
kubectl rollout status deployment/web
kubectl get pods -o wide | awk '{print $1, $3, $7}'
```

**Expected:** three pods, on both workers.

**3.2 Break it.**

```bash
kubectl delete $(kubectl get pod -o name | head -n 1)
kubectl rollout status deployment/web
kubectl get pods
```

**Expected:** three again; one is only seconds old, with a **new name**. You deleted one pod, the controller counted two, the ledger said three.

**3.3 Take a server away.** Maintenance on `lab-worker`:

```bash
kubectl drain lab-worker --ignore-daemonsets --delete-emptydir-data > /dev/null 2>&1; echo "drained: $?"
kubectl rollout status deployment/web
kubectl get nodes lab-worker
kubectl get pods -o wide | awk 'NR>1{print $7}' | sort | uniq -c
kubectl uncordon lab-worker
```

**Expected:** `SchedulingDisabled`, and all three pods on `lab-worker2`. After `uncordon`, new pods may go there again; the old ones stay where they are.

**Why it matters:** on your servers in Module 8, you moved the customers away before you stopped a node. Here it's one command, for every application at once.

**3.4 Change your mind in the file.**

```bash
sed -i 's/replicas: 3/replicas: 5/' web.yaml
kubectl diff -f web.yaml | grep '^[+-] .*replicas'
kubectl apply -f web.yaml
kubectl rollout status deployment/web
kubectl get deployment web
```

**Expected:** `-  replicas: 3`, `+  replicas: 5`, and then `5/5`.

**The ticket is closed:** you tell the API server what you want. etcd remembers it, and the controllers never stop comparing.

## Break-fix challenge (10 minutes)

A colleague's first deployment:

```bash
cat broken/first.yaml
kubectl apply -f broken/first.yaml
```

There are **three** faults, one behind the other. Done when `kubectl get deployment first` shows `2/2`. Helpful: `kubectl get pods`, `kubectl describe pod`, `kubectl events`.

<details>
<summary>Solution</summary>

1. **`selector` does not match template `labels`:** the label is `frist`. The API server refuses the file.
2. **`Pending`, `Insufficient memory`:** no node has 64 GB free. 64 **Mi** was meant.
3. **`ErrImagePull`, `ImagePullBackOff`:** there is no tag `stabel`.

```bash
sed -i 's/frist/first/' broken/first.yaml
kubectl apply -f broken/first.yaml
until kubectl events | grep -m 1 -o 'Insufficient memory'; do sleep 1; done
sed -i 's/64Gi/64Mi/' broken/first.yaml
kubectl apply -f broken/first.yaml
until kubectl get pods | grep -m 1 -oE 'ErrImagePull|ImagePullBackOff'; do sleep 1; done
sed -i 's/stabel/stable/' broken/first.yaml
kubectl apply -f broken/first.yaml
kubectl rollout status deployment/first --timeout=60s
kubectl get deployment first
```

</details>

## Clean up

```bash
kubectl config set-context --current --namespace=default
kubectl delete namespace play
```

The cluster stays: you need it all day.

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `connection refused` from `kubectl` | no cluster, or it still starts | `lab status`, then `lab cluster` |
| a node is `NotReady` | it has just started | wait a minute; then `lab cluster` |
| a pod stays `Pending` | no node fits | `kubectl describe pod <name>`, last lines |
| nothing in `kubectl get pods` | another namespace | `kubectl get pods -A` |

**Next:** Module 18. Operations: "When the portal hangs, restart it by itself; when we release, no downtime."
