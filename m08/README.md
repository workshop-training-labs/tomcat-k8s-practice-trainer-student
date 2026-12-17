# M8 · High availability and production readiness

You put two portal servers behind one address, kill one of them while a visitor is working, and restart both without an error.

> **Ticket LB-108** · from: the engagement lead
>
> "One server is one outage. Give us two, and restarts nobody notices."
>
> **Done when:** both servers restart one after the other under steady visitors, with no errors and no lost sessions (Exercise 3).

**Time:** about 75 minutes (Exercise 1: 15 min, Exercise 2: 20 min, Exercise 3: 20 min, Exercise 4: 5 min, break-fix: 15 min).

**You need:** Tomcat, Apache httpd and `portal.war`. `lab start m08` provides them and stops the portal server you used so far.

## Before you start

```bash
lab update
lab start m08
cd ~/lab/work/m08
URL=http://app1.lab.local:8008/portal/api/info
alive() { until curl -sf http://localhost:8${1}80/portal/health/live; do sleep 0.5; done; }   # alive <1|2>: wait for a node
```

```
                        ┌──► node1 :8180 ─┐
 visitor ──► httpd :8008│                 │ copies of the sessions
                        └──► node2 :8280 ─┘
```

In production, the two servers are on two machines. Here both run on your VM; the configuration is the same apart from the addresses.

## Exercise 1: Two servers from one installation

**1.1 Make two nodes.** In Module 2 you separated the program (`CATALINA_HOME`) from an instance (`CATALINA_BASE`). Now that pays off:

```bash
./make-node.sh 1
./make-node.sh 2
diff -r node1 node2
```

**Expected:** the only differences are the node's name (`jvmRoute`), its ports and its number. `server.xml` and the WAR are identical.

**1.2 Start both as services.** One unit file serves both. `%i` stands for whatever comes after the `@`:

```bash
grep -E '%|Restart' tomcat@.service
mkdir -p ~/.config/systemd/user && cp tomcat@.service ~/.config/systemd/user/
systemctl --user daemon-reload
systemctl --user start tomcat@node1 tomcat@node2
alive 1; alive 2
for p in 8180 8280; do curl -s http://localhost:$p/portal/api/info | jq -c '[.node, .visits]'; done
```

**Expected:** `live` twice, then `["node1",1]` and `["node2",1]`. These are *user* services, so they need no `sudo`. On a real server the file belongs in `/etc/systemd/system`.

**1.3 Do they know each other?**

```bash
grep -hoE 'Replication member added|memberAdded' node*/logs/catalina*.log | sort | uniq -c
grep -c 'distributable' ~/lab/work/app/portal/src/main/webapp/WEB-INF/web.xml
```

**Expected:** at least one entry per node, then `1`. Session copies need three things: the `<Cluster>` in `server.xml`, `<distributable/>` in the application, and session data that can be sent over a network (`Serializable`).

## Exercise 2: One address for both

**2.1 Start the balancer.**

```bash
sed -n '/<Proxy/,/<\/Proxy>/p' balancer.conf
cp balancer.conf /etc/httpd/conf.d/portal.conf
sudo httpd -t && sudo systemctl restart httpd
until curl -sf -o /dev/null $URL; do sleep 0.5; done
for i in 1 2 3 4; do curl -s $URL | jq -c '[.node, .visits]'; done
```

**Expected:** `node1` and `node2` take turns, always with visit `1`. Without a cookie, every request is a new visitor.

**2.2 A visitor who comes back.**

```bash
rm -f jar
for i in 1 2 3; do curl -s -b jar -c jar $URL | jq -c '[.node, .visits, .session]'; done
```

**Expected** (your node and session number differ):

```
["node2",1,"28CF6D90D2BAFE6CB1336A7D1EB0B45B.node2"]
["node2",2,"28CF6D90D2BAFE6CB1336A7D1EB0B45B.node2"]
["node2",3,"28CF6D90D2BAFE6CB1336A7D1EB0B45B.node2"]
```

The session number ends in `.node2`. Tomcat adds its `jvmRoute`, and the balancer reads it and sends the visitor back to the same node. That's a **sticky session**.

**2.3 Predict, then pull the plug.** The visitor's server dies at once, without a chance to say goodbye. What do the next three requests return?

```bash
NODE=$(curl -s -b jar -c jar $URL | jq -r .node); echo "the visitor is on $NODE"
systemctl --user kill -s KILL tomcat@$NODE
for i in 1 2 3; do curl -s -b jar -c jar -o answer -w '%{http_code} ' $URL; jq -c '[.node, .visits, .session]' answer 2>/dev/null || echo "error page"; done
```

**Expected:** usually one `502` with an error page, then `200` from the **other** node, with the visit counter **continuing**. The end of the session number has changed too.

- The balancer learns that a node is dead only when a request fails. It doesn't repeat that request by itself, because it can't know whether the node had already carried it out. Think of a payment.
- The counter continues because the **DeltaManager** had sent each change of the session to the other node.

**2.4 It comes back by itself.**

```bash
alive ${NODE#node}
systemctl --user show tomcat@$NODE -p NRestarts
until curl -s -o /dev/null $URL; ./traffic.sh 1 | grep Ok && ./traffic.sh 2 | grep Ok; do sleep 1; done
```

**Expected:** `live`, `NRestarts=1`, and both nodes `Init Ok`. `Restart=on-failure` started it, and the balancer tries a failed node again after five seconds (`retry=5`).

## Exercise 3: A restart nobody notices

**3.1 The simple way.** `visitors.sh` plays visitors without a pause until you stop it. Restart one node after the other:

```bash
./visitors.sh & sleep 2
for n in 1 2; do
  systemctl --user restart tomcat@node$n
  alive $n
  until ./traffic.sh $n | grep Ok; do sleep 0.5; done
done
touch stop; wait
```

**Expected** (your numbers differ): more than a thousand good answers, **a handful of errors**, no lost sessions. Better than one server, but somebody noticed.

**3.2 Tell the balancer first.** Take the node out, restart it, wait until it's ready, and put it back:

```bash
./visitors.sh & sleep 2
for n in 1 2; do
  ./traffic.sh $n out
  systemctl --user restart tomcat@node$n
  alive $n
  ./traffic.sh $n in
done
touch stop; wait
```

**Expected:** `errors: 0, lost sessions: 0`. In our tests, three runs out of three.

**The ticket is closed.** The order is the whole trick: **out, restart, ready, in**. On Day 5, Kubernetes does exactly these four steps for you, and calls it a rolling update.

`traffic.sh` presses the buttons of the balancer's status page. See it yourself on your VM's desktop: <http://app1.lab.local:8008/balancer-manager>.

## Exercise 4: Is it ready for production?

Go through the list with your neighbour. Which points does today's setup meet, and which are still open?

| Question | You saw it in |
|---|---|
| Does it start after a reboot, and after a crash? | M2, M8 |
| Are configuration, secrets and program separate? | M2, M3 |
| Is the Manager closed to visitors, and is the security audit clean? | M5 |
| Is HTTPS in front, with a plan for the certificate's renewal? | M4 |
| Do logs, metrics and a thread dump exist **before** the incident? | M6 |
| Are threads, pool and database limits matched to each other? | M7 |
| Has someone tested a failover and a restart under load? | M8 |
| What's still there only once? | today: httpd, the database, the VM |

The last line matters most. Two Tomcats behind **one** httpd and **one** database are still one outage away, just in another place.

## Break-fix challenge (15 minutes)

A colleague rebuilt the setup from memory:

```bash
cp broken/balancer.conf /etc/httpd/conf.d/portal.conf
cp broken/node.xml node2/conf/server.xml
systemctl --user restart tomcat@node2; alive 2
sudo systemctl restart httpd
until curl -sf -o /dev/null $URL; do sleep 0.5; done
./check.sh
```

There are **three** faults. Every page works. Done when `./check.sh` reports no open points. The comparison from 1.1 helps with one of them.

<details>
<summary>Solution</summary>

1. **Visitors jump between the nodes:** `stickysession=JSESSION` instead of `JSESSIONID`. The balancer looks for a cookie that doesn't exist. The copies hide the fault most of the time; an application with fast clicks loses data now and then, which is much harder to find.
2. **Sessions aren't copied:** somebody put the `<Cluster>` block in node2's `server.xml` into a comment "while testing". `diff -r node1 node2` shows it. Nothing looks wrong until the day a node dies.
3. **Anyone can switch your servers off:** `Require all granted` on `/balancer-manager`.

```bash
cp balancer.conf /etc/httpd/conf.d/portal.conf
cp node.xml node2/conf/server.xml
systemctl --user restart tomcat@node2; alive 2
sudo httpd -t && sudo systemctl restart httpd
until curl -sf -o /dev/null $URL; do sleep 0.5; done
./check.sh
```

</details>

## Clean up

```bash
systemctl --user stop tomcat@node1 tomcat@node2
sudo systemctl stop httpd
rm -rf /etc/httpd/conf.d/portal.conf ~/.config/systemd/user/tomcat@.service node1 node2 jar answer
systemctl --user daemon-reload
```

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `503 Service Unavailable` | the balancer has marked both nodes as failed | check both with `alive`, then wait five seconds |
| `Address already in use` in a node's log | an older node still runs | `systemctl --user stop 'tomcat@*'` |
| The visit counter starts at 1 after a failover | no copies: `<distributable/>` is missing, or one node runs without its `<Cluster>` | `diff -r node1 node2` |
| `visitors.sh` doesn't end | the file `stop` is missing | `touch stop` in `~/lab/work/m08` |
| `Failed to connect to bus` | you became `student` with `su` | open a normal terminal on the desktop |

**Next:** Day 3. You pack the portal into a container, so that all of this fits into one file you can ship.
