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

## Day 3: Put it in a box

| Module | Ticket | You do |
|---|---|---|
| [M9 · Container fundamentals](m09/README.md) | LB-109 | find a container's process, follow its life, limit it |
| [M10 · Images, layers and registries](m10/README.md) | LB-110 | a private registry, names that can be trusted, a clean disk |
| [M11 · Containerfile best practices](m11/README.md) | LB-111 | a build that reuses its steps and doesn't run as root |
| [M12 · Containerising Tomcat 11 applications](m12/README.md) | LB-112 | one portal image for test and production |

Slides as PDF: [M9](slides/m09-slides.pdf) · [M10](slides/m10-slides.pdf) · [M11](slides/m11-slides.pdf) · [M12](slides/m12-slides.pdf)

## Day 4: Run the whole stack

| Module | Ticket | You do |
|---|---|---|
| [M13 · Container networking](m13/README.md) | LB-113 | portal and database find each other by name, behind two walls |
| [M14 · Storage and data persistence](m14/README.md) | LB-114 | a named volume, a backup, and a restore that works |
| [M15 · Compose, multi-container apps and Quadlet](m15/README.md) | LB-115 | the whole stack from one file, then as systemd services |
| [M16 · Container security and image optimisation](m16/README.md) | LB-116 | scan, slim down and lock the portal's container |

Slides as PDF: [M13](slides/m13-slides.pdf) · [M14](slides/m14-slides.pdf) · [M15](slides/m15-slides.pdf) · [M16](slides/m16-slides.pdf)

## Day 5: Go live on Kubernetes

| Module | Ticket | You do |
|---|---|---|
| [M17 · Kubernetes architecture and the kind cluster](m17/README.md) | LB-117 | create a cluster, find its parts, watch it repair itself |
| [M18 · Workloads: Deployments, rolling updates, probes](m18/README.md) | LB-118 | a portal that restarts itself, and a release without an error |
| [M19 · Services, Ingress, ConfigMaps and Secrets](m19/README.md) | LB-119 | test and production side by side, no password in any file |
| [M20 · Storage, autoscaling and the troubleshooting clinic](m20/README.md) | LB-120 | a disk, a wave, three calls, and the go-live |

Slides as PDF: [M17](slides/m17-slides.pdf) · [M18](slides/m18-slides.pdf) · [M19](slides/m19-slides.pdf) · [M20](slides/m20-slides.pdf)

## How the guides work

- Copy and run each command block, then compare with **Expected**. Times, process numbers and session names differ.
- Work in `~/lab/work`. `~/lab/course` is replaced by updates.
- Behind? `lab start m03` brings your VM to the start of Module 3. It saves your Tomcat configuration first.
- Each module ends with a **break-fix challenge**. Try it before you open the solution.

[The course app](app/README.md) is the portal you work on all week.
