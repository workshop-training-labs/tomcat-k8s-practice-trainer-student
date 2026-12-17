# M6 · Logging, monitoring and troubleshooting

You collect the evidence that was missing last night: how long each request took, how busy the threads were, what each thread was doing, and what filled the memory.

> **Ticket LB-106** · from: operations
>
> "Last night the portal hung and nobody knew why. Next time we want the evidence."
>
> **Done when:** Prometheus shows the busy threads, and a thread dump names the line of code that holds them (Exercise 3).

**Time:** about 85 minutes (Exercise 1: 15 min, Exercise 2: 15 min, Exercise 3: 20 min, Exercise 4: 20 min, break-fix: 15 min).

**You need:** the portal on Tomcat. `lab start m06` provides it.

## Before you start

```bash
lab update
lab start m06
cd ~/lab/work/m06
MYIP=$(hostname -I | cut -d' ' -f1)
```

**Four kinds of evidence**, and the question each one answers:

| Evidence | Question | Lasts |
|---|---|---|
| Access log | Which requests were slow, and since when? | until it is deleted |
| Metrics | What changed over time? | as long as Prometheus keeps it |
| Thread dump | What is every thread doing **now**? | gone after a restart |
| Heap dump | What fills the memory **now**? | gone after a restart |

## Exercise 1: An access log that answers questions

**1.1 Add the time taken.** The default log says what was asked and what came back, but not how long it took:

```bash
grep -A 1 'ms}T' server.xml
cp server.xml /opt/tomcat/conf/server.xml
sudo systemctl restart tomcat
until curl -sf http://localhost:8080/portal/health/live; do sleep 1; done
curl -s "http://localhost:8080/portal/slow?ms=700"
curl -s -o /dev/null http://localhost:8080/portal/
tail -n 2 /opt/tomcat/logs/localhost_access_log.$(date +%F).txt
```

**Expected** (times and thread numbers differ):

```
0:0:0:0:0:0:0:1 - [17/Dec/2026:10:39:44 +0530] "GET /portal/slow?ms=700 HTTP/1.1" 200 22 704 http-nio-8080-exec-2
0:0:0:0:0:0:0:1 - [17/Dec/2026:10:39:44 +0530] "GET /portal/ HTTP/1.1" 200 1016 5 http-nio-8080-exec-3
```

The last two fields are new: **704 milliseconds**, and the thread that did the work.

| In the pattern | Writes |
|---|---|
| `%h %u %t` | client address, signed-in user, time |
| `%r %s %b` | request, status, bytes |
| `%{ms}T` | time taken in milliseconds |
| `%I` | thread name: the link between this log and a thread dump |

**1.2 Find the slowest requests.**

```bash
for ms in 120 900 40 300; do curl -s -o /dev/null "http://localhost:8080/portal/work?ms=$ms"; done
grep http-nio /opt/tomcat/logs/localhost_access_log.$(date +%F).txt | tail -n 10 | awk '{print $(NF-1), "ms", $6}' | sort -rn | head -n 3
```

**Expected:** of the last ten requests, the slowest first, with `/portal/work?ms=900` on top.

**Why it matters:** "the portal is slow" becomes "this page, since 08:57, 900 ms instead of 40". That is a sentence a developer can work with.

## Exercise 2: Numbers over time

Tomcat and the JVM publish their own numbers inside the process, through an interface called **JMX**. An **exporter** turns them into a web page, and **Prometheus** reads that page every five seconds and keeps the history.

```
 Tomcat (JMX numbers) ──► exporter, port 9404 ──► Prometheus, port 9090 ──► you
```

**2.1 Start the exporter inside Tomcat.** It's a Java *agent*, loaded by an option in `setenv.sh`:

```bash
cp jmx.yml /opt/tomcat/conf/
AGENT=$(ls /opt/dist/jmx-exporter/*.jar)
echo "CATALINA_OPTS=\"-Xmx512m -javaagent:$AGENT=9404:/opt/tomcat/conf/jmx.yml\"" > /opt/tomcat/bin/setenv.sh
sudo systemctl restart tomcat
until curl -sf http://localhost:8080/portal/health/live; do sleep 1; done
curl -s http://localhost:9404/metrics | grep -E 'threadpool.*8080|requestcount.*8080|^jvm_memory_used'
```

**Expected:** among others `tomcat_threadpool_currentthreadsbusy{connector="http-nio-8080"}`, `tomcat_threadpool_maxthreads{...} 10.0` and the JVM's used memory.

**2.2 Start Prometheus.** It runs in a container, which you learn about on Day 3:

```bash
podman run -d --name prometheus --network host \
  -v ./prometheus.yml:/etc/prometheus/prometheus.yml:ro,Z docker.io/prom/prometheus
q() { curl -s http://localhost:9090/api/v1/query --data-urlencode "query=$1" | jq -r '.data.result[] | "\(.metric.connector // .metric.job)  \(.value[1])"'; }
until q up | grep 'tomcat  1'; do sleep 1; done
q tomcat_threadpool_maxthreads
```

**Expected:** `tomcat  1` (1 means "I can read it"), then the limits of both connectors: `http-nio-8080  10` and `http-nio-127.0.0.1-8081  5`.

Open <http://localhost:9090> in the browser on your VM's desktop, enter `tomcat_threadpool_currentthreadsbusy`, choose **Graph**, and leave it open for Exercise 3.

## Exercise 3: Last night, again

**3.1 A password for operations.** The thread dump comes from the Manager app:

```bash
OPS_PW=$(openssl rand -hex 12)
sed -i "s#^</tomcat-users>#  <user username=\"ops\" password=\"$OPS_PW\" roles=\"manager-script\" />\n</tomcat-users>#" /opt/tomcat/conf/tomcat-users.xml
sudo systemctl restart tomcat
until curl -sf http://localhost:8080/portal/health/live; do sleep 1; done
```

**3.2 Make it hang.** Fourteen visitors open a page that waits a minute. Tomcat has ten threads for them:

```bash
for i in $(seq 14); do curl -s -o /dev/null "http://localhost:8080/portal/slow?ms=60000" & done
until curl -s http://localhost:9404/metrics | grep 'threadsbusy.*8080.* 10.0'; do sleep 0.5; done
systemctl is-active tomcat
curl -s -m 2 http://localhost:8080/portal/health/live || echo "8080: no answer"
curl -s -m 2 http://localhost:8081/portal/health/live
```

**Expected:** ten busy threads, `active`, `8080: no answer`, and then `live` from port 8081.

This is last night: the service is `active`, the error log is empty, and nobody gets in. Port 8081 still answers, because it's a second connector with **its own five threads**. Operations keep a door that visitors can't block.

**3.3 Take the evidence before you restart.**

```bash
curl -s -u "ops:$OPS_PW" http://localhost:8081/manager/text/threaddump > dump-$(date +%F).txt
grep -c 'lab.portal.OpsServlet.doGet' dump-*.txt
grep -A 7 'http-nio-8080-exec-1"' dump-*.txt
```

**Expected:**

```
10
"http-nio-8080-exec-1" Id=37 cpu=36447191 ns usr=30000000 ns blocked 1 for -1 ms waited 3 for -1 ms
   java.lang.Thread.State: TIMED_WAITING
        locks java.util.concurrent.locks.ReentrantLock$NonfairSync@7e7f05a3
        locks org.apache.tomcat.util.threads.ThreadPoolExecutor$Worker@198536f6
        at java.base@25.0.5.1/java.lang.Thread.sleepNanos0(Native Method)
        at java.base@25.0.5.1/java.lang.Thread.sleepNanos(Thread.java:509)
        at java.base@25.0.5.1/java.lang.Thread.sleep(Thread.java:540)
        at lab.portal.OpsServlet.doGet(OpsServlet.java:40)
```

Read it from the top down to the first line of **your own** code: `OpsServlet.java:40`. All ten visitors' threads stand on the same line. In real life the line above it is usually a database or network call without a time limit.

**3.4 What does the history say?**

```bash
until q tomcat_threadpool_currentthreadsbusy | grep 'http-nio-8080  10'; do sleep 1; done
```

**Expected:** `http-nio-8080  10`. In the browser, the graph shows the minute when it rose from 0 to 10 and stayed there.

**3.5 Now restart.**

```bash
sudo systemctl restart tomcat; wait
until curl -sf http://localhost:8080/portal/health/live; do sleep 1; done
```

**The ticket is closed:** you know when it began (the graph), which page it was (the access log), and which line of code holds the threads (the dump). A restart alone would have fixed it until tomorrow night, and destroyed the proof.

## Exercise 4: Where did the memory go?

The tools that come with Java (`jcmd`, VisualVM, JDK Mission Control) talk only to processes of the **same user**. The portal's Tomcat belongs to `tomcat`, so you start a small one of your own.

**4.1 A Tomcat with a leak.** It has only 64 MB, and a page that keeps every statement it ever made:

```bash
/opt/tomcat/bin/makebase.sh leaky > /dev/null
cp /opt/tomcat/conf/web.xml leak/server.xml leaky/conf/
mkdir -p leaky/webapps/ROOT && cp leak/statement.jsp leaky/webapps/ROOT/
echo "CATALINA_OPTS=\"-Xmx64m -XX:+HeapDumpOnOutOfMemoryError -XX:HeapDumpPath=$PWD/leaky/logs\"" > leaky/bin/setenv.sh
CATALINA_HOME=/opt/tomcat CATALINA_BASE=$PWD/leaky /opt/tomcat/bin/catalina.sh run > leaky/logs/out.txt 2>&1 &
until curl -sf http://localhost:8280/statement.jsp | grep memory; do sleep 1; done
LEAKY=$(jcmd -l | awk '/Bootstrap/{print $1}'); echo "process $LEAKY"
```

**Expected:** `statements in memory: 1`, then a process number. The instance needs a `setenv.sh` of its own: without one it would use the other Tomcat's, and its exporter port is taken.

**4.2 Watch it grow.**

```bash
count() { jcmd $LEAKY GC.class_histogram | grep -E 'class name|\[B |Statement'; }
count
for i in $(seq 100); do curl -s -o /dev/null http://localhost:8280/statement.jsp; done
count
```

**Expected:** the number of `statement_jsp$Statement` objects grows by 100, and `[B` (byte arrays: the content of the statements) by about 20 MB. `jcmd` cleans up unused objects before it counts, so what you see is really still in use.

**4.3 Record a healthy minute** for comparison later. **Flight Recorder** is built into Java and costs almost nothing:

```bash
jcmd $LEAKY JFR.start duration=5s filename=$PWD/leaky/logs/healthy.jfr > /dev/null
until [ -s leaky/logs/healthy.jfr ]; do sleep 1; done
jfr summary leaky/logs/healthy.jfr | grep -E 'Duration|Start'
```

**Expected:** `Duration: 5 s`. Stretch: open the file with `jmc` (JDK Mission Control) on the desktop.

**4.4 Until it breaks.**

```bash
while curl -sf -m 5 -o /dev/null http://localhost:8280/statement.jsp; do :; done
grep -m 2 -E 'OutOfMemoryError|Heap dump file' leaky/logs/out.txt
ls -lh leaky/logs/*.hprof
kill -0 $LEAKY && echo "the process is still there"
for i in 1 2 3 4 5; do
  curl -s -m 4 -o /dev/null http://localhost:8280/statement.jsp || { echo "and answers nobody"; break; }
done
```

**Expected:** `java.lang.OutOfMemoryError: Java heap space`, a dump of about 70 MB, then `the process is still there` and `and answers nobody`. The threads that should accept visitors have died. (Now and then it answers one or two more requests first, so the loop asks up to five times.) systemd would report this Tomcat as `active`.

It may even ignore a normal stop, so end it with the `KILL` signal:

```bash
kill -KILL $LEAKY; wait
```

**Why it matters:** add `-XX:+ExitOnOutOfMemoryError` in production. Then the process ends, and systemd (or Kubernetes) starts a fresh one. The heap dump is written first, so you keep the evidence.

**4.5 Stretch: look inside.** On the desktop, start `visualvm`, choose **File → Load**, open the `.hprof` file and click **Objects**. Sort by size: `byte[]` leads, and its owner is `statement_jsp$Statement`, held by the list `CACHE`.

A heap dump contains everything that was in memory: names, balances, passwords. Treat it like a copy of the database.

## Break-fix challenge (15 minutes)

Someone tidied the monitoring on Friday evening:

```bash
cp broken/jmx.txt /opt/tomcat/conf/jmx.yml
cp broken/server.xml /opt/tomcat/conf/
cat broken/prometheus.yml > prometheus.yml
sudo systemctl restart tomcat; podman restart prometheus > /dev/null
until curl -sf -o /dev/null http://localhost:9090/-/ready; do sleep 1; done
systemctl is-active tomcat
./check.sh
```

There are **three** faults, one in each file. Done when `./check.sh` reports no open points. After a change in `prometheus.yml`, run `podman restart prometheus` and give it ten seconds.

```bash
sudo journalctl -u tomcat -n 100 --no-pager -o cat | grep -A 6 'Failed to start'
until curl -s http://localhost:9090/api/v1/targets | jq -r '.data.activeTargets[] | .scrapeUrl, .lastError' | grep -B 1 refused; do sleep 1; done
```

<details>
<summary>Solution</summary>

1. **Tomcat doesn't start.** `jmx.yml` has a missing `}` in its last line, and the journal names the place: `expected ',' or '}'`. The exporter runs inside Tomcat's process, and when it fails at the start, it takes Tomcat down with it. Tomcat's own logs say nothing; the journal does. Monitoring can be the cause of an outage: test its configuration like any other change.
2. **Prometheus reads the wrong port:** 9405 instead of 9404. `lastError` says `connection refused`. The portal works, so nobody notices until the next incident, when the graph is empty.
3. **The operations port is open to everybody:** `address="127.0.0.1"` is missing on the connector for 8081. Nothing fails. Only a test from another address finds it.

```bash
sed -i 's/labels: { context: "$2"$/labels: { context: "$2" }/' /opt/tomcat/conf/jmx.yml
sed -i 's/<Connector port="8081" protocol="HTTP\/1.1"/& address="127.0.0.1"/' /opt/tomcat/conf/server.xml
sed 's/9405/9404/' broken/prometheus.yml > prometheus.yml
sudo systemctl restart tomcat; podman restart prometheus > /dev/null
until curl -sf http://localhost:8080/portal/health/live; do sleep 1; done
until q up | grep 'tomcat  1'; do sleep 1; done
./check.sh
```

</details>

## Clean up

```bash
podman rm -f prometheus
sed -i '/username="ops"/d' /opt/tomcat/conf/tomcat-users.xml
rm -rf leaky dump-*.txt
unset OPS_PW LEAKY
```

`lab start m07` puts Tomcat back as installed.

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| Tomcat ends at once after you added the agent | a typo in `jmx.yml` or in the path, or port 9404 is taken | `sudo journalctl -u tomcat -n 30 --no-pager` |
| `up` is 0 | Prometheus can't reach port 9404 | `curl localhost:9404/metrics`, then the port in `prometheus.yml` |
| `jcmd` lists no process, or `AttachNotSupportedException` | the process belongs to another user | use the Manager's `threaddump` |
| `401` from the Manager | `OPS_PW` is empty in a new terminal | 3.1 again |
| `podman run`: the name `prometheus` is already in use | it's still there from an earlier try | `podman rm -f prometheus` |

**Next:** [Module 7](../m07/README.md): the DBA lead has counted the connections, and isn't happy.
