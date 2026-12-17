# M2 · Configuration deep dive: server.xml, web.xml, context.xml

You deploy a small page for the branches, replace its raw error page, limit how many requests Tomcat works on at once, and set the JVM's memory. Each change shows which file it belongs in.

> **Ticket LB-102** · from: branch operations
>
> "Branches see a bare stack trace when a page fails, and the portal is slow at 9 a.m."
>
> **Done when:** errors show a friendly page (Exercise 2), and you can say how many requests Tomcat handles at once and what happens to the rest (Exercise 3).

**Time:** about 85 minutes (Exercise 1: 15 min, Exercise 2: 20 min, Exercise 3: 25 min, Exercise 4: 10 min, break-fix: 15 min).

**You need:** Tomcat on port 8080, as at the end of Module 1.

## Before you start

```bash
lab update
lab start m02
cd ~/lab/work/m02
```

`lab start m02` puts Tomcat's configuration back as installed (your own copy is saved first) and copies this module's files to `~/lab/work/m02`.

| File | Covers | Read |
|---|---|---|
| `conf/server.xml` | the server: ports, threads, hosts | at start only |
| `conf/web.xml` | defaults for **every** application | when an application starts |
| an application's `WEB-INF/web.xml` | that one application; wins over `conf/web.xml` | Tomcat watches it and reloads the application |
| `conf/context.xml` | Tomcat settings for every application | watched too |
| `conf/Catalina/localhost/<name>.xml` | Tomcat settings for one application: the **context descriptor** | picked up while Tomcat runs |
| `bin/setenv.sh` | the JVM: memory and other Java options | at start only |

## Exercise 1: Deploy with a context descriptor

**1.1 Put the application outside `webapps`.** The branch page is a plain folder with HTML and JSP files:

```bash
cp -r branch /opt/apps/
cat branch.xml
cp branch.xml /opt/tomcat/conf/Catalina/localhost/
until curl -sf http://localhost:8080/branch/; do sleep 1; done
```

**Expected:**

```
<?xml version="1.0" encoding="UTF-8"?>
<!-- Context descriptor: the file name (branch.xml) becomes the address (/branch) -->
<Context docBase="/opt/apps/branch" />
<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><title>Branch page</title></head>
<body><h1>Larkfield branch page</h1><p>Opening hours: 09:00 to 16:00.</p></body></html>
```

You didn't restart anything. The host looks for new applications every 10 seconds, because `server.xml` says `autoDeploy="true"`.

**Why it matters:** the application's files and its Tomcat settings are now apart. Developers deliver the folder. Operations own the descriptor, and later put the database connection there (Module 7).

**1.2 From JSP to Java.** Open a JSP once, then find what Jasper made of it:

```bash
curl -s http://localhost:8080/branch/slow.jsp; echo
find /opt/tomcat/work -name 'slow_jsp*'
```

**Expected** (the answer takes a second on purpose):

```

served by http-nio-8080-exec-3
/opt/tomcat/work/Catalina/localhost/branch/org/apache/jsp/slow_jsp.java
/opt/tomcat/work/Catalina/localhost/branch/org/apache/jsp/slow_jsp.class
```

Jasper wrote a Java class and compiled it at the first request. That is why the first visitor after a deployment waits longest.

**1.3 What the default servlet does.** Files such as `index.html` are served by Tomcat's *default servlet*:

```bash
curl -sI http://localhost:8080/branch/index.html
curl -s -o /dev/null -w '%{http_code}\n' http://localhost:8080/branch/errors/
```

**Expected:** `HTTP/1.1 200` with an `ETag` and a `Last-Modified` header, so browsers can ask "has it changed?" instead of downloading again. The folder gives `404`: Tomcat doesn't list a folder's files (`listings` is `false` in `conf/web.xml`). Leave it that way.

## Exercise 2: Friendly error pages

**2.1 See what the branches see.**

```bash
curl -s http://localhost:8080/branch/fail.jsp | sed 's/<[^>]*>/\n/g' | grep -E 'HTTP Status|ledger|JspServletWrapper.java|Apache Tomcat' | sort -u
```

**Expected:** the error page shows the source line with `ledger lookup failed for branch 0417`, Java class names and the exact version, `Apache Tomcat/11.0.30`. Useless to a customer, and a gift to an attacker.

**2.2 Give the application its own error pages.**

```bash
diff branch/WEB-INF/web.xml web-errors.xml
cp web-errors.xml /opt/apps/branch/WEB-INF/web.xml
until curl -s http://localhost:8080/branch/fail.jsp | grep -q Sorry; do sleep 1; done
curl -s -w '%{http_code}\n' http://localhost:8080/branch/fail.jsp
curl -s -w '%{http_code}\n' http://localhost:8080/branch/no-such-page
```

**Expected:** "Sorry, this page isn't available" with status `500`, then "We can't find that page" with `404`. The status code stays the true one, so monitoring still sees the error.

Again no restart: Tomcat watches `WEB-INF/web.xml` and reloaded the application.

**2.3 The details aren't lost.** They are where they belong, in the log:

```bash
grep -h 'ledger lookup failed' /opt/tomcat/logs/localhost.$(date +%F).log | tail -n 1
```

**Expected:** `java.lang.IllegalStateException: ledger lookup failed for branch 0417`.

**2.4 A net under everything.** Error pages in `web.xml` cover one application. An address outside every application still gives Tomcat's own page:

```bash
curl -s http://localhost:8080/branch-old/ | grep -o 'Apache Tomcat/[0-9.]*'
```

**Expected:** `Apache Tomcat/11.0.30`. The `ErrorReportValve` in the next exercise's `server.xml` switches that off for the whole host.

## Exercise 3: Connectors and threads, or why 9 a.m. is slow

Every request being worked on needs a **thread**. `slow.jsp` takes one second, like a page that waits for a database.

```
 browser ──► acceptCount ──► maxConnections ──► maxThreads ──► your page
             (queue in        (connections       (requests
              the OS)          Tomcat holds)      worked on)
```

**3.1 Measure the default.** Send 50 requests, all at the same time, and count the answers:

```bash
time (seq 50 | xargs -P 50 -I{} curl -s -o /dev/null -w '%{http_code}\n' http://localhost:8080/branch/slow.jsp | sort | uniq -c)
```

**Expected:** `50 200` (fifty answers with status 200) and a `real` time of a little over 1 second. The default allows 200 threads, so all 50 are served side by side.

**3.2 Your own limits.** Read the changed file first:

```bash
sed -n '/<Executor/,/<\/Connector>/p' server-tuned.xml
cp server-tuned.xml /opt/tomcat/conf/server.xml
sudo systemctl restart tomcat
until curl -sf -o /dev/null http://localhost:8080/branch/; do sleep 1; done
curl -s http://localhost:8080/branch/slow.jsp; echo
```

**Expected:** the answer now says `served by web-...`: the thread name comes from your `namePrefix`.

| Setting | Meaning | Here |
|---|---|---|
| `Executor` | a named thread pool that connectors can share | `webPool` |
| `maxThreads` | requests worked on at the same time | 20 |
| `maxConnections` | open connections Tomcat holds; those above `maxThreads` wait | 200 |
| `acceptCount` | the operating system's queue once `maxConnections` is reached; beyond it, connections are refused | 50 |
| `connectionTimeout` | how long Tomcat waits for a client that connects but sends nothing | 20 000 ms |

**3.3 Predict, then measure.** 50 requests of one second each, 20 threads: how long?

```bash
time (seq 50 | xargs -P 50 -I{} curl -s -o /dev/null -w '%{http_code}\n' http://localhost:8080/branch/slow.jsp | sort | uniq -c)
```

**Expected:** again `50 200`, but `real` is now a little over 3 seconds. Three waves: 20 + 20 + 10. Nobody got an error; the last ten simply waited.

**Why it matters:** this is what "slow at 9 a.m." looks like: the pages aren't slower, the visitors are queueing. More threads help only while the thing they wait for can take it. 200 threads that all open a database connection only move the queue to the database. Module 7 measures that.

**3.4 HTTP/2.** The `<UpgradeProtocol>` line lets a client switch to HTTP/2, which carries many requests over one connection:

```bash
curl -s -o /dev/null -w 'HTTP/%{http_version}\n' http://localhost:8080/branch/
curl -s -o /dev/null -w 'HTTP/%{http_version}\n' --http2 http://localhost:8080/branch/
```

**Expected:** `HTTP/1.1`, then `HTTP/2`. Browsers use HTTP/2 only over HTTPS, which you add in Module 4.

**AJP**, the third protocol in `server.xml`, is an older binary protocol between Apache httpd and Tomcat. It's commented out, and it should stay that way unless you need it: since 2020 it requires a shared `secret`, because an open AJP port let attackers read files. A normal HTTP proxy does the same job (Module 4).

**3.5 And the version number?**

```bash
curl -s http://localhost:8080/branch-old/ | grep -c 'Apache Tomcat/' || true
```

**Expected:** `0`. The `ErrorReportValve` hides the version and stack traces on Tomcat's own error pages.

## Exercise 4: Memory and JVM options

JVM options don't go into `catalina.sh`, which the next upgrade replaces. They go into `setenv.sh`, which is yours.

**4.1 What does the JVM use now?** Without a setting, the heap may grow to a quarter of the server's memory:

```bash
java -XX:+PrintFlagsFinal -version 2>/dev/null | grep -w MaxHeapSize
free -b | awk '/Mem/{print "a quarter of memory:", int($2/4)}'
```

**Expected:** two numbers close to each other, around 4 GB on this server.

**4.2 Set it yourself.**

```bash
cat >> /opt/tomcat/bin/setenv.sh <<'SETENV'
CATALINA_OPTS="-Xms256m -Xmx512m -XX:+HeapDumpOnOutOfMemoryError -XX:HeapDumpPath=/opt/tomcat/logs"
SETENV
sudo systemctl restart tomcat
until curl -sf -o /dev/null http://localhost:8080/branch/; do sleep 1; done
ps -o args= -C java | grep -oE -- '-Xm[sx][0-9]+m'
```

**Expected:** `-Xms256m` and `-Xmx512m`.

| Option | Meaning |
|---|---|
| `-Xms` / `-Xmx` | heap size at start / at most |
| `-XX:+HeapDumpOnOutOfMemoryError` | when memory runs out, write a file that shows what filled it (Module 6) |
| `CATALINA_OPTS` | used only when Tomcat **starts** |
| `JAVA_OPTS` | used also by the **stop** command: don't put memory settings there |

**The ticket is closed:** branches see a friendly page, and you know the limit (20 requests at a time), what happens to the 21st (it waits), and where to change it.

## Break-fix challenge (15 minutes)

Someone changed three files in a hurry. Put their versions in place and restart:

```bash
cp broken/setenv.sh /opt/tomcat/bin/setenv.sh
cp broken/server.xml /opt/tomcat/conf/server.xml
cp broken/web.xml /opt/apps/branch/WEB-INF/web.xml
sudo systemctl restart tomcat; sleep 5
systemctl is-active tomcat
curl -s -m 5 -o /dev/null -w '%{http_code}\n' http://localhost:8080/branch/
```

There is **one fault in each file**. Done when the branch page answers `200`, `/branch/no-such-page` shows the friendly page, and `slow.jsp` is served by a `web-` thread.

```bash
sudo journalctl -u tomcat -n 15 --no-pager -o cat
grep -hE 'SEVERE|WARNING|IllegalArgument' /opt/tomcat/logs/catalina.$(date +%F).log | tail -n 5
```

<details>
<summary>Solution</summary>

1. **`setenv.sh`: `-Xmx512`** has no unit, so it means 512 **bytes**. The JVM refuses to start, and Tomcat's own logs stay empty because Tomcat never ran. Only `journalctl` shows it: `Initial heap size set to a larger value than the maximum heap size`. Write `-Xmx512m`.
2. **`web.xml`: `errors/notfound.html`** must start with a slash. Tomcat runs, but the application doesn't start, so every page of `/branch` is `404`. Write `/errors/notfound.html`.
3. **`server.xml`: `executor="webpool"`**, but the pool is called `webPool`. Names are case-sensitive. Tomcat starts and serves pages, only not from your pool. This is the dangerous kind: nothing looks broken until 9 a.m.

```bash
echo 'CATALINA_OPTS="-Xms256m -Xmx512m"' > /opt/tomcat/bin/setenv.sh
sed -i 's#<location>errors/#<location>/errors/#' /opt/apps/branch/WEB-INF/web.xml
sed -i 's/executor="webpool"/executor="webPool"/' /opt/tomcat/conf/server.xml
sudo systemctl restart tomcat; sleep 4
curl -s http://localhost:8080/branch/no-such-page | grep -o '<h1>.*</h1>'
curl -s http://localhost:8080/branch/slow.jsp; echo
```

</details>

## Clean up

```bash
rm /opt/tomcat/conf/Catalina/localhost/branch.xml
while curl -sf -o /dev/null http://localhost:8080/branch/; do sleep 1; done
rm -r /opt/apps/branch
```

Your `server.xml` and `setenv.sh` may stay. `lab start m03` puts everything back as installed for Module 3.

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| A change in `server.xml` has no effect | it is read only at start | `sudo systemctl restart tomcat` |
| `404` on the whole application | it didn't start, or the descriptor's `docBase` is wrong | read `logs/catalina.*.log` and `logs/localhost.*.log` |
| Tomcat doesn't start and its logs are empty | the JVM itself refused, usually a typo in `setenv.sh` | `sudo journalctl -u tomcat -n 20 --no-pager` |
| `sed -i` says `couldn't open temporary file` in `/opt/tomcat/bin` | `sed -i` makes a new file, and you may only change `setenv.sh` itself | edit it with `vi` or `nano` |
| The descriptor was deleted and the application is gone | that is how undeploying works | copy the descriptor back |

**Next:** [Module 3](../m03/README.md) builds the portal and deploys it.
