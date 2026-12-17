# Tomcat, Podman and Kubernetes Foundations

Student guides and lab files for the 5-day course. On your lab VM they are in `~/lab/course`; `lab update` refreshes them.

**The story:** you are a platform engineer at Ternwick Platform Services, a company that runs applications for banks and insurers. Your new client is Larkfield Cooperative Bank. Its portal runs on one old server. By Friday 16:00 it runs on Kubernetes, and you moved it there. (Both companies are made up.)

## Day 1: The portal moves house

| Module | Ticket | You do |
|---|---|---|
| [M1 · Tomcat 11 architecture and installation](m01/README.md) | LB-101 | install a second Tomcat and run it as a non-root service |
| [M2 · Configuration deep dive](m02/README.md) | LB-102 | error pages, threads, memory |
| [M3 · Deployment, the Manager app and the move to Jakarta](m03/README.md) | LB-103 | build and deploy the portal, migrate an old one, run two versions |
| [M4 · Virtual hosts, reverse proxy and TLS](m04/README.md) | LB-104 | two sites, nginx in front, HTTPS |

Slides as PDF: [M1](slides/m01-slides.pdf) · [M2](slides/m02-slides.pdf) · [M3](slides/m03-slides.pdf) · [M4](slides/m04-slides.pdf)

## Day 2: Ready for production

| Module | Ticket | You do |
|---|---|---|
| [M5 · Security hardening](m05/README.md) | LB-105 | a login from the database, protected forms, the Manager only for admins, an audit |
| [M6 · Logging, monitoring and troubleshooting](m06/README.md) | LB-106 | response times, Prometheus, thread dumps, a memory leak |
| [M7 · Performance tuning and load testing](m07/README.md) | LB-107 | JMeter before and after a connection pool |
| [M8 · High availability and production readiness](m08/README.md) | LB-108 | two Tomcats behind a balancer, failover, restarts without errors |

Slides as PDF: [M5](slides/m05-slides.pdf) · [M6](slides/m06-slides.pdf) · [M7](slides/m07-slides.pdf) · [M8](slides/m08-slides.pdf)

The guides for Days 3 to 5 are added here before each day.

## How the guides work

- Copy and run each command block, then compare with **Expected**. Times, process numbers and session names differ.
- Work in `~/lab/work`. `~/lab/course` is replaced by updates.
- Behind? `lab start m03` brings your VM to the start of Module 3. It saves your Tomcat configuration first.
- Each module ends with a **break-fix challenge**. Try it before you open the solution.

[The course app](app/README.md) is the portal you work on all week.
