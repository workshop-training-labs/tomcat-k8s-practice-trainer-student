# M7 · Performance tuning and load testing

You measure the portal under load, find out what it spends its time on, give it a connection pool, and measure again.

> **Ticket LB-107** · from: the DBA lead
>
> "The portal opens a new database connection for every page. Month-end will kill us."
>
> **Done when:** the portal uses a JNDI connection pool and the JMeter run shows the difference (Exercise 3).

**Time:** about 80 minutes (Exercise 1: 10 min, Exercise 2: 15 min, Exercise 3: 20 min, Exercise 4: 20 min, break-fix: 15 min).

**You need:** the portal and its database. `lab start m07` provides both, with the portal as it is today: without a pool.

## Before you start

```bash
lab update
lab start m07
cd ~/lab/work/m07
P=http://localhost:8080/portal
use() {   # use <descriptor>: deploy the portal with these settings and wait until it is ready
  cp "$1" /opt/tomcat/conf/Catalina/localhost/portal.xml
  sudo systemctl restart tomcat
  until curl -s -o /dev/null $P/health/live; do sleep 1; done; sleep 1
  curl -s $P/api/info | jq -r '"database: " + .database'
}
```

Close other programs on the VM while you measure. Anything else that runs changes your numbers.

## Exercise 1: Is the DBA right?

**1.1 Count.** PostgreSQL counts the connections (it says *sessions*) that were ever opened:

```bash
curl -s $P/api/info | jq -r .database
count() { podman exec portal-db psql -U portal -d portal -tAc "select sessions from pg_stat_database where datname='portal'"; }
BEFORE=$(count)
for i in $(seq 50); do curl -s -o /dev/null $P/account; done; sleep 2
echo "50 pages opened $(( $(count) - BEFORE - 1 )) connections"
```

**Expected:** `per_request`, then `50 pages opened 50 connections`. The DBA is right.

**1.2 Why is that bad?** For each new connection, PostgreSQL starts a new process, checks the password, and throws everything away after two short queries. It's like hiring a new teller for every customer.

## Exercise 2: Measure before you change anything

**2.1 Read the test plan.** **JMeter** plays many visitors at once. `portal.jmx` says who does what:

```bash
grep -oE '(num_threads|ramp_time|duration|HTTPSampler.path|name="1")">[^<]*' portal.jmx
```

**Expected:** 40 visitors (`users`), all there after 2 seconds, for 15 seconds, on `/portal/account`. Each answer must contain `LCB-0001`: a fast error page doesn't count as a success. `jmeter` without options opens the same plan on the desktop.

**2.2 Warm up, then measure.** Java gets faster in its first seconds, because it compiles the code it uses most. Throw the first run away:

```bash
./measure.sh 40 8 > /dev/null
./measure.sh 40 | tee before.txt
```

**Expected** (your numbers differ):

```
summary =   5457 in 00:00:15 =  360.5/s Avg:   103 Min:     7 Max:   231 Err:     0 (0.00%)
database connections opened: 5457
```

| Field | Means | Here |
|---|---|---|
| `360.5/s` | **throughput**: pages per second | 360 |
| `Avg: 103` | **response time**: what one visitor waits, in milliseconds | 103 ms |
| `Err` | wrong or missing answers | none |

## Exercise 3: A connection pool

A **pool** opens a few connections once and lends them out. A page borrows one, uses it for a few milliseconds and gives it back.

**3.1 Define the pool in the descriptor.**

```bash
sed -n '/<Resource/,/\/>/p' portal-2-pool.xml
use portal-2-pool.xml
```

**Expected:** the `Resource`, then `database: pool`. You didn't change the portal. It asks Tomcat for something called `jdbc/portal`, through a directory named **JNDI**, and uses it when it's there.

| Setting | Meaning | Here |
|---|---|---|
| `maxTotal` | connections at most | 20 |
| `minIdle`, `maxIdle` | how many stay open when nobody needs them | 5 to 20 |
| `maxWaitMillis` | how long a page waits for a free connection before it gives up | 5000 |
| `testOnBorrow` | check a connection before lending it, so that a database restart heals by itself | `SELECT 1` |
| `removeAbandoned...` | take back a connection that a page forgot to return, and log which code it was | after 60 s |

**3.2 The same test again.**

```bash
./measure.sh 40 8 > /dev/null
./measure.sh 40 | tee after.txt
cat before.txt after.txt
```

**Expected** (your numbers differ, the proportion doesn't):

```
summary =   5457 in 00:00:15 =  360.5/s Avg:   103 Min:     7 Max:   231 Err:     0 (0.00%)
database connections opened: 5457
summary =  63399 in 00:00:15 = 4215.4/s Avg:     8 Min:     1 Max:    51 Err:     0 (0.00%)
database connections opened: 0
```

About **ten times** as many pages, and each one answered in 8 ms instead of 103. During the test, hardly any connection had to be opened: the warm-up had already filled the pool.

**The ticket is closed**, with numbers that the DBA can check.

**Why it matters:** the same server, the same code, the same database. Nobody bought hardware. Measure first, find the one thing that takes the time, change only that, and measure again.

## Exercise 4: How big should the pool be?

**4.1 Predict, then measure a pool of 2.** Forty visitors, two connections. How bad will it be?

```bash
sed 's/maxTotal="20" maxIdle="20" minIdle="5"/maxTotal="2" maxIdle="2" minIdle="1"/' portal-2-pool.xml > portal-3-small.xml
use portal-3-small.xml
./measure.sh 40 8 > /dev/null
./measure.sh 40
```

**Expected:** slower than with 20, but in our test still about 3000 pages per second, **eight times** as many as without a pool. A page needs its connection for less than a millisecond, so two can serve many visitors in turn.

**4.2 Month-end: 150 visitors.**

```bash
use portal-1-direct.xml; ./measure.sh 150 8 > /dev/null; ./measure.sh 150
use portal-2-pool.xml;   ./measure.sh 150 8 > /dev/null; ./measure.sh 150
```

**Expected:** without a pool, about the same throughput as with 40 visitors, but each one waits around 400 ms. Some runs also show errors (in our tests 0 in one run and 3% in the next): the database has refused connections with `sorry, too many clients already`. With the pool, thousands of pages per second and no errors.

Look at the first result again. Nearly four times the visitors, and no more pages per second: the server is **saturated**. From there on, more visitors only mean longer waiting.

**4.3 The upper limit belongs to the database.**

```bash
podman exec portal-db psql -U portal -d portal -tAc 'show max_connections'
```

**Expected:** `100`, for **all** applications together. The rule:

> number of Tomcats × `maxTotal` + everything else < `max_connections`

Two Tomcats with 20 each are fine. Ten Pods on Kubernetes with 20 each are not. Remember this on Day 5, when the portal scales by itself.

| | Too small | Too big |
|---|---|---|
| Pool | pages wait for a connection | the database has more work at once than it can do |
| Threads (Module 2) | visitors wait for a thread | threads wait for the pool instead |
| **Choose** | start with 10 to 20 | raise it only when a measurement shows waiting |

## Break-fix challenge (15 minutes)

A colleague typed the pool in by hand. "The portal works", they say:

```bash
use broken/portal.xml
curl -s $P/account | grep -o 'LCB-0001'
```

It does. But there are **three** faults in the descriptor. Done when `use` says `database: pool` and `./measure.sh 40` shows no errors.

Put a copy next to it (`cp broken/portal.xml mine.xml`), repair `mine.xml`, and run `use mine.xml` after each change.

```bash
curl -s $P/health/ready
grep -hoE 'FATAL: .*|Cannot get a connection.*' /opt/tomcat/logs/localhost.$(date +%F).log | tail -n 2
```

<details>
<summary>Solution</summary>

1. **The portal doesn't use the pool:** `use` says `database: per_request`. The name is `jdbc/Portal`, and the portal asks for `jdbc/portal`. It finds nothing and quietly falls back to the slow way. Every page works; only a measurement shows it.
2. **Now the portal uses the pool, and the database refuses it.** `/health/ready` says `not ready`. The password is `${portal.db.pasword}`, a property that doesn't exist, so Tomcat sends those very characters as the password.
3. **Single pages work, and under load most fail** (80% in our test, and look how fast: errors are quick, which is why the test plan checks the content)**:** `maxTotal="2"` together with `maxWaitMillis="5"`. A page that doesn't get a connection within 5 milliseconds gives up. One visitor never sees it; forty do.

```bash
sed 's#jdbc/Portal#jdbc/portal#' broken/portal.xml > mine.xml; use mine.xml; curl -s $P/health/ready
sed -i 's/pasword/password/' mine.xml; use mine.xml; curl -s $P/health/ready; ./measure.sh 40
sed -i 's/maxTotal="2" maxIdle="2" minIdle="1" maxWaitMillis="5"/maxTotal="20" maxIdle="20" minIdle="5" maxWaitMillis="5000"/' mine.xml
use mine.xml; ./measure.sh 40
```

</details>

## Clean up

```bash
rm -f result.jtl jmeter.log portal-3-small.xml mine.xml
```

Keep `before.txt` and `after.txt`: they're your evidence. The database stays.

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `database: none` | the descriptor has no `portal.db.url`, or isn't deployed | `use portal-1-direct.xml` |
| `No suitable driver` | the JDBC driver isn't in `/opt/tomcat/lib` | `lab start m07` puts it there |
| `sorry, too many clients already` | more connections than `max_connections` | smaller pools, fewer instances |
| `Cannot get a connection` | the pool is empty: too small, or a page doesn't give connections back | look for `abandoned` in the log first |
| JMeter shows 100% errors at once | the portal isn't ready or shows another account | open `/portal/account` with `curl` |
| Very different numbers in each run | no warm-up, or something else runs on the VM | run it again, alone |

**Next:** [Module 8](../m08/README.md): one server is one outage.
