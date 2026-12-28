<div align="center">

# 🚚 AWS to GCP Migration

### A Live Three-Tier App Moved from AWS to Google Cloud with Google's Own Migration Services

### Migration Center · Migrate to Virtual Machines · Database Migration Service · HA VPN with BGP · Terraform · Keyless CI/CD

[![Status](https://img.shields.io/badge/Status-Completed-brightgreen)](#-results)
[![Terraform](https://img.shields.io/badge/Terraform-1.9%2B-844FBA?logo=terraform&logoColor=white)](https://www.terraform.io)
[![Google Cloud](https://img.shields.io/badge/Google%20Cloud-Target-4285F4?logo=googlecloud&logoColor=white)](https://cloud.google.com)
[![AWS](https://img.shields.io/badge/AWS-Source-FF9900?logo=amazonwebservices&logoColor=white)](https://aws.amazon.com)
[![PostgreSQL](https://img.shields.io/badge/PostgreSQL-16-4169E1?logo=postgresql&logoColor=white)](https://www.postgresql.org)
[![HA VPN](https://img.shields.io/badge/HA%20VPN-4%20IPsec%20tunnels%20%2B%20BGP-34A853?logo=googlecloud&logoColor=white)](#-connecting-the-two-clouds)
[![GitHub Actions](https://img.shields.io/badge/CI%2FCD-GitHub%20Actions-2088FF?logo=githubactions&logoColor=white)](.github/workflows/terraform.yml)
[![OIDC](https://img.shields.io/badge/Auth-Keyless%20OIDC%20on%20both%20clouds-FF6D00)](#-cicd-keyless-on-both-clouds)
[![Data loss](https://img.shields.io/badge/Orders%20lost-0-brightgreen)](#-results)
[![Downtime](https://img.shields.io/badge/Downtime-52%20minutes-blue)](#-cutover-timeline)
[![Rollback](https://img.shields.io/badge/Rollback%20rehearsal-passed-brightgreen)](#-rollback-rehearsal)

![Architecture: three tiers on AWS, the migration services in the middle, and three tiers on Google Cloud](docs/images/architecture.png)

</div>

---

*A small orders application ran on AWS: a Linux web server, a Windows app server and a managed PostgreSQL database. This project moved all three to Google Cloud the way an enterprise would: discover, assess, replicate, test, cut over, validate, rehearse a rollback and decommission. Everything ran on real infrastructure in both clouds, and every step has a screenshot.*

> **Everything was destroyed after the demo.** This is a hands-on lab, not a client project. The repository keeps the code and the evidence.

---

## 📋 Table of Contents

- [🎯 The Problem](#-the-problem)
- [💡 The Answer in 60 Seconds](#-the-answer-in-60-seconds)
- [🏆 Results](#-results)
- [🧭 Architecture](#-architecture)
- [🧰 Google Cloud Services Used](#-google-cloud-services-used)
- [🧱 What Was Built](#-what-was-built)
- [🚦 The Migration in 8 Steps](#-the-migration-in-8-steps)
- [🔎 Assessment](#-assessment)
- [🔗 Connecting the Two Clouds](#-connecting-the-two-clouds)
- [⏱ Cutover Timeline](#-cutover-timeline)
- [🔙 Rollback Rehearsal](#-rollback-rehearsal)
- [⚡ How to Get Close to Zero Downtime](#-how-to-get-close-to-zero-downtime)
- [🔁 CI/CD: Keyless on Both Clouds](#-cicd-keyless-on-both-clouds)
- [🔐 Security](#-security)
- [🧠 What I Found Along the Way](#-what-i-found-along-the-way)
- [💰 Cost](#-cost)
- [🚀 Reproduce It](#-reproduce-it)
- [🧹 Clean Up](#-clean-up)
- [🚧 Known Limitations](#-known-limitations)
- [📖 Glossary](#-glossary)
- [📸 Screenshots](#-screenshots)
- [📁 Repository Layout](#-repository-layout)

---

## 🎯 The Problem

A company runs an application on AWS and wants it on Google Cloud. Users are placing orders while the move is prepared, so three things must hold:

- **No order may be lost** or saved twice.
- **The stop must be short** and planned.
- **There must be a tested way back** if the new side has a problem.

Each tier also needs a different method, because a Linux server, a Windows server and a managed database do not move the same way.

| Tier | AWS source | Google Cloud target | Migration service |
|---|---|---|---|
| **Web** | EC2 `t3.micro`, Ubuntu 24.04, Nginx | Compute Engine `e2-small` | Migrate to Virtual Machines |
| **App** | EC2 `t3.small`, Windows Server 2022, IIS | Compute Engine `e2-medium` | Migrate to Virtual Machines |
| **Database** | RDS PostgreSQL 16, `db.t4g.micro` | Cloud SQL for PostgreSQL 16 | Database Migration Service |

---

## 💡 The Answer in 60 Seconds

1. **Prepare the target first.** Terraform builds a private network, firewall rules, server identities and private DNS on Google Cloud.
2. **Discover and assess.** Migration Center lists the source servers and database, and estimates size and cost.
3. **Copy the servers while they run.** Migrate to Virtual Machines copies the disks, then only the changes. A test clone proves that each server starts.
4. **Connect the clouds privately.** HA VPN with BGP links the two networks for the database copy.
5. **Copy the database while it runs.** Database Migration Service copies all rows, then sends every new change.
6. **Cut over.** Stop new orders, compare both databases, promote Cloud SQL, move the servers, and switch two private DNS names.
7. **Prove the way back, then remove everything.** The old environment was started again as a rehearsal, and then both clouds were cleaned up.

The servers find each other by name, and the names are the same on both sides. **The application needed no change.**

---

## 🏆 Results

| | 28 December 2026 |
|---|---|
| **Downtime** | 52 minutes, from 4:59 PM to 5:51 PM |
| **Orders lost** | 0 (208 before, 208 after, and the next one was 209) |
| **Changes to the application** | None |
| **Public addresses on the migrated servers** | None |
| **Rollback rehearsal** | Old environment back in under 10 minutes |
| **Left running afterwards** | Nothing |

The application page shows where each tier is running, so the move is visible on screen.

**Before: all three tiers on AWS**

![The application with all three tiers on AWS](docs/snapshots/aws/09-orders-placed-on-aws.png)

**After: all three tiers on Google Cloud, with the first new order (209)**

![The application with all three tiers on Google Cloud, with order 209](docs/snapshots/gcp/cutover/19-order-209-on-google-cloud.png)

---

## 🧭 Architecture

The diagram at the top shows the full picture. This is the same flow in short:

```mermaid
flowchart LR
  user([Browser])
  subgraph aws [AWS, ap-south-1]
    web1[Linux VM<br/>Nginx]
    app1[Windows VM<br/>IIS]
    db1[(RDS<br/>PostgreSQL 16)]
    web1 --> app1 --> db1
  end
  subgraph gcp [Google Cloud, asia-south1]
    web2[Linux VM<br/>Nginx]
    app2[Windows VM<br/>IIS]
    db2[(Cloud SQL<br/>PostgreSQL 16)]
    web2 --> app2 --> db2
  end
  user --> web1
  user -. after cutover .-> web2
  web1 == Migrate to VMs ==> web2
  app1 == Migrate to VMs ==> app2
  db1 == Database Migration Service<br/>over HA VPN ==> db2
```

### Networks

| Network | Range | Used for |
|---|---|---|
| **AWS source VPC** | `10.20.0.0/16` | The web, app and database subnets |
| **Google Cloud `mig-web`** | `10.50.0.0/24` | Migrated Linux server |
| **Google Cloud `mig-app`** | `10.50.1.0/24` | Migrated Windows server |
| **Google Cloud `mig-db`** | `10.50.2.0/24` | Private endpoint of Cloud SQL |
| **Google Cloud `mig-dms`** | `10.50.3.0/24` | Database copy traffic to AWS |

The ranges do not overlap, which the VPN needs.

### Private names

Both clouds have a private DNS zone called `shopdemo.internal`. The web server calls `app`, and the app server calls `db`. During the cutover, only the answers change:

| Name | On AWS | On Google Cloud |
|---|---|---|
| `app.shopdemo.internal` | The Windows server on EC2 | `mig-app` |
| `db.shopdemo.internal` | The RDS database | The private endpoint of Cloud SQL |

---

## 🧰 Google Cloud Services Used

| Service | Purpose in this project |
|---|---|
| **Migration Center** | Inventory, sizing and cost estimate |
| **Migrate to Virtual Machines** | Disk replication, test clones and cutover of both servers |
| **Database Migration Service** | Continuous copy from RDS to Cloud SQL |
| **Cloud SQL for PostgreSQL** | The new managed database, with no public address |
| **Compute Engine** | The migrated servers |
| **HA VPN and Cloud Router** | Private, encrypted path to AWS with BGP routing |
| **Private Service Connect** | Private access to Cloud SQL, and from Cloud SQL to the VPN |
| **Cloud DNS** | Private names for the app and database tiers |
| **Identity-Aware Proxy** | Admin access with no public address |
| **Workload Identity Federation** | Keyless logins for GitHub |
| **Secret Manager** | Passwords for the database migration |

---

## 🧱 What Was Built

Terraform is split into four stacks, so each part can be built and destroyed on its own.

| Stack | Resources | What it creates |
|---|---|---|
| **`gcp-landing-zone`** | 16 | VPC, four subnets with flow logs, firewall rules, one identity for each server, private DNS zone |
| **`aws-source`** | 36 | VPC, subnets, security groups, both EC2 servers, RDS, private DNS zone, roles for Session Manager |
| **`aws-vpn`** | 22 | HA VPN gateway, Cloud Router, four tunnels with BGP, and the AWS side |
| **`gcp-database`** | 4 | Cloud SQL, its private address and endpoint, and the network attachment |

### The application

| Part | What it does |
|---|---|
| [`app/web/index.html`](app/web/index.html) | The page: three status boxes, an order form and the latest orders |
| [`app/api/api.ashx`](app/api/api.ashx) | The API on IIS. It reads products, and reads and adds orders |
| [`app/db/schema.sql`](app/db/schema.sql) | Two tables, `products` and `orders`, with 200 sample orders |

Both tables have a primary key. Without one, the continuous copy cannot carry changes and deletions of rows.

---

## 🚦 The Migration in 8 Steps

- [x] **1. Landing zone:** VPC, subnets, firewall, VM identities, private DNS
- [x] **2. AWS source:** the application running on AWS
- [x] **3. Discover and assess:** Migration Center
- [x] **4. Replicate the VMs:** and run a test clone
- [x] **5. Connect the clouds:** HA VPN with BGP
- [x] **6. Replicate the database:** continuous replication to Cloud SQL
- [x] **7. Cut over:** database, VMs, then DNS
- [x] **8. Validate, rehearse a rollback, decommission**

| Step | How it was checked |
|---|---|
| **Test clones** | Each server was started on Google Cloud, tested and deleted, while AWS kept running |
| **VPN** | [`check-vpn.sh`](bootstrap/check-vpn.sh) checked the tunnels, BGP sessions, learned routes and the database port |
| **Database copy** | A new order placed on AWS (208) appeared in Cloud SQL, with 0 errors |
| **Ready to cut over** | [`cutover.sh check`](bootstrap/cutover.sh) returned `READY FOR CUTOVER` |
| **After the cutover** | `cutover.sh verify` returned `ALL THREE TIERS RUN ON GOOGLE CLOUD` |

---

## 🔎 Assessment

Google's discovery client collected the two servers and the database, using a temporary AWS login. Migration Center then compared two ways to pay for the suggested machines:

| | On demand, per month | 3-year commitment, per month | Saving |
|---|---|---|---|
| Servers | $112.18 | $71.68 | 36% |
| Database | $100.51 | $50.90 | 49% |
| **Total** | **$212.69** | **$122.58** | **42%** |

This is the estimate for production-style machines, not the cost of this lab. A sensible plan is to run on demand first, watch the real usage for a few weeks, and commit only after that.

---

## 🔗 Connecting the Two Clouds

| Setting | Google Cloud | AWS |
|---|---|---|
| **Gateway** | HA VPN with two addresses | Virtual private gateway |
| **Connections** | Four tunnels | Two Site-to-Site VPN connections, two tunnels each |
| **BGP number (ASN)** | 65010 | 64512 |
| **Routes announced** | Only `10.50.3.0/24` | `10.20.0.0/16` |
| **Encryption** | IKEv2, AES-256, SHA-256, group 14 | The same, with the weaker default options turned off |

Only the AWS database subnets learn the route to Google Cloud, and only port 5432 is open. The VPN carried the database copy. The server disks were copied by Migrate to Virtual Machines, which does not need the VPN.

**How the private database copy works:** Cloud SQL has no public address, so it cannot reach AWS by itself. A **network attachment** in the `mig-dms` subnet lets it send traffic into the VPC, and from there through the VPN to RDS.

---

## ⏱ Cutover Timeline

All times are India time on 28 December 2026.

| Time | Step | Result |
|---|---|---|
| **4:59 PM** | Stopped the web server on AWS. **The downtime starts** | No new order can arrive |
| 5:01 PM | Compared both databases | 208 orders on each side, last order 208 |
| 5:02 PM | Checked the copy | 0 errors, no delay |
| 5:05 PM | Promoted Cloud SQL | Completed at 5:06 PM |
| 5:06 PM | Set the order counter to 208 | The next order is 209 |
| 5:10 PM | Started the cutover of both servers together | Google stops the AWS servers and copies the last changes |
| About 5:33 PM | Both servers ready | `src-web` took about 15 minutes, `src-app` about 23 |
| 5:48 PM | Switched the private names and tested | All three tiers on Google Cloud |
| **5:51 PM** | Placed the first order. **The downtime ends** | Order 209, written by Google Cloud |

**The easy step to forget is the order counter.** PostgreSQL takes new order numbers from a counter that is separate from the rows. If the counter is behind, the next order gets a number that already exists, and saving it fails:

```sql
SELECT setval(pg_get_serial_sequence('public.orders', 'order_id'), (SELECT max(order_id) FROM orders));
```

---

## 🔙 Rollback Rehearsal

No real rollback was needed, because the cutover worked. The way back was still tested:

| Check | Result |
|---|---|
| Started both old AWS servers | The app was back in under 10 minutes, with nothing to repair |
| Page | All three boxes showed **AWS** |
| Orders | 208, the state at the moment of the cutover |

![The old environment running again on AWS with 208 orders](docs/snapshots/aws/28-rollback-app-back-on-aws.png)

**The limit:** order 209 was missing, because it was placed on Google Cloud. So the first new order is the point of no return. After it, a rollback must first copy the new orders back.

---

## ⚡ How to Get Close to Zero Downtime

**This version is a design. It was not built here.** The longest part of the 52 minutes was moving the servers, about 23 minutes. The servers hold no orders, so they could be ready in advance:

| | This project | Servers first |
|---|---|---|
| **New servers** | Created during the downtime | Running and tested before it |
| **Work during the downtime** | Move the servers and switch the database | Switch the database only |
| **Downtime** | 52 minutes, measured | About 2 to 5 minutes, estimated |
| **Fits** | Any server, also one with its own data | Servers that hold no data |

The switch would be: read-only mode on AWS, check that the delay is zero, promote Cloud SQL, set the counter, move the users. Real zero needs two-way replication, and an app that is built for it.

---

## 🔁 CI/CD: Keyless on Both Clouds

GitHub Actions runs Terraform for both clouds with **no stored cloud keys**. Each cloud trusts a short-lived token that GitHub issues for this repository only.

```mermaid
flowchart LR
    M["Manual run on main"] --> C["Check<br/>format and validate"]
    C -->|plan| P["Read-only identities"]
    C -->|apply or destroy| E["Environment lab-apply"]
    E --> A["Write identities"]
    P --> T["GitHub OIDC token"]
    A --> T
    T --> G["Google Cloud<br/>Workload Identity Federation"]
    T --> W["AWS<br/>IAM role via OIDC provider"]
```

| Cloud | Mechanism | Plan (read-only) | Apply |
|---|---|---|---|
| **Google Cloud** | Workload Identity Federation | `tf-plan` | `tf-apply`, trusted only from `lab-apply` |
| **AWS** | IAM OIDC provider and roles | `aws-to-gcp-plan` | `aws-to-gcp-apply`, trusted only from `lab-apply` |

- **Pull requests** only check format and validity. They get no cloud login.
- **Destroy** needs the stack name typed as confirmation.
- **Public logs stay clean.** The run shows a short summary of the changes, never the full plan.
- **State** is kept in a private, versioned Cloud Storage bucket.
- **No approval gate in this demo.** A reviewer rule can be added to `lab-apply` in the repository settings.

**The server migration is keyless too.** Migrate to Virtual Machines accepts only an access key or a temporary login. [`m2vm-aws.sh`](bootstrap/m2vm-aws.sh) gets a 12-hour login through workload identity federation and gives it to the service, so no access key was ever created for it.

---

## 🔐 Security

- **No stored cloud keys in the pipeline.** GitHub Actions uses Workload Identity Federation for Google Cloud and an OIDC role for AWS.
- **Separate identities** for plan (read-only) and apply. Apply is trusted only from the `lab-apply` environment.
- **No open SSH or RDP.** Administration goes through AWS Session Manager and Google Cloud IAP.
- **Small public surface.** On AWS, only the web page accepted traffic from the internet, and only from one address. The Google Cloud servers had no external IP.
- **Firewall rules by identity.** On Google Cloud, the rules target the service accounts of the servers instead of network tags.
- **Each tier talks only to the next one.** The database accepts connections only from the app tier and, during the copy, from the replication subnet.
- **Encryption everywhere it matters.** Disks, the database connection and the VPN are encrypted.
- **Least privilege for the app.** Its database login can read products and read or add orders, nothing else.
- **Database passwords stay out of Terraform state.** They are created outside Terraform, and kept in AWS Secrets Manager and Google Secret Manager.
- **Temporary rights are removed.** The Windows server could read the administrator password only during setup.

---

## 🧠 What I Found Along the Way

The useful part of a lab is what goes wrong. Each of these happened for real.

| # | What happened | Cause | Fix |
|---|---|---|---|
| 1 | The first Terraform plan failed | The read-only identity could not write the first, empty state file | The setup script now creates that file, so the identity stays read-only |
| 2 | The new project had SSH and RDP open to the internet | Google creates a `default` network with these rules | The setup script now deletes it |
| 3 | AWS CloudShell did not open | AWS was still verifying the new account | Ran the discovery client on a laptop with a temporary login |
| 4 | The discovery client rejected the service name `vm` | The installed version uses `ec2` and `rds` | Used the names of that version |
| 5 | Migrate to Virtual Machines does not accept OIDC | It takes only an access key or a temporary login | A script gets the temporary login through OIDC |
| 6 | **Test-Clone** was grey although the copy was finished | The target details were not set | Set the machine type, network and identity first |
| 7 | A second test clone was refused with "already exists" | The first request had already created the server | Used the first one. A forgotten clone would block the cutover in the same way |
| 8 | The migration source showed `FAILED` after a new login | The old login had expired, and the status was read too early | Checked again a few minutes later. A login lasts 12 hours at most |
| 9 | The source connection profile was refused with "invalid argument" | The database name was missing | Added `postgres`, and the script now shows which field is wrong |
| 10 | The AWS page timed out | The home internet address had changed, and the page allows only one | Updated the `MY_IP` secret and applied the stack again |
| 11 | A database password was visible in copied terminal output | It was printed to the screen to be used once | Replaced it and disabled the old one |

**The most useful lesson:** Terraform deletes only what it built. The migration services and scripts created more, so both clouds needed a separate check at the end.

---

## 💰 Cost

These are estimates from the running hours, before tax. Real bills arrive a day or two later.

| What | Rough cost |
|---|---|
| AWS servers, database, disks and addresses | About $0.10 per hour |
| VPN, both clouds together | About $0.30 to $0.45 per hour |
| Cloud SQL | About $0.10 per hour |
| Migrated servers on Google Cloud | About $0.16 per hour, mostly the Windows server and its licence |
| **The last 24 hours of the project** | **About $7 to $10 in total** |

The VPN is the largest hourly item, so build it late and remove it first.

---

## 🚀 Reproduce It

**You need:** a Google Cloud project with billing, an AWS account, and a copy of this repository on GitHub. Change the project ID, repository name and owner ID in `bootstrap/` and in the workflow file. Everything runs from GitHub Actions, Google Cloud Shell and the two consoles.

**1. One-time setup**

- **Google Cloud, in Cloud Shell:** `bash bootstrap/gcp.sh <project-id> <monthly-budget>`
- **AWS, in the console:** create a CloudFormation stack from [`bootstrap/aws-github-oidc.yaml`](bootstrap/aws-github-oidc.yaml)
- **GitHub, repository secrets:**

   | Secret | Value |
   |---|---|
   | `GCP_PROJECT_NUMBER` | Printed by the Google Cloud setup |
   | `AWS_ACCOUNT_ID` | Shown in the CloudFormation outputs |
   | `MY_IP` | Your public IPv4 address, without `/32` |

**2. Build and migrate**

Run the **terraform** workflow for each stack: first `plan`, then `apply`.

| Order | What | How |
|---|---|---|
| 1 | Landing zone | Workflow: `gcp-landing-zone` |
| 2 | AWS source | Workflow: `aws-source` with **first_build** ticked. When the app works, apply again without the tick to remove the setup permission |
| 3 | Assessment | Run the Migration Center discovery client against AWS and import the result |
| 4 | Server copy | `m2vm-aws.sh setup`, then a CloudFormation stack from [`aws-m2vm-role.yaml`](bootstrap/aws-m2vm-role.yaml), then `m2vm-aws.sh source <aws-account>`. Start the replication and run a test clone in the console |
| 5 | VPN | Workflow: `aws-vpn`, then `check-vpn.sh database` |
| 6 | Database copy | Workflow: `gcp-database`, then `database.sh login`, [`prepare-source.ps1`](app/db/prepare-source.ps1) on the Windows server, and `database.sh connect`. Create and start the migration job in the console |
| 7 | App login | [`export-app-login.ps1`](app/db/export-app-login.ps1) prepares the same login for Cloud SQL |
| 8 | Cutover | `cutover.sh check`, the steps in the [timeline](#-cutover-timeline), then `cutover.sh dns` and `cutover.sh verify` |

`prepare-source.ps1` needs the administrator password of RDS. Apply `aws-source` with **first_build** ticked before it, and without the tick after it.

---

## 🧹 Clean Up

Terraform deletes only what it built. The migration services and scripts create more, so the order matters:

1. Finalize the server migrations, and stop the source servers.
2. Destroy `aws-vpn`: run the workflow with `destroy` and type the stack name to confirm.
3. Delete the database migration job, then its connection profile.
4. Remove the two private names with `bash bootstrap/cutover.sh dns-remove`.
5. Delete the migrated servers with their disks, then the Cloud SQL instance.
6. Destroy `aws-source`, then `gcp-database`, then `gcp-landing-zone`.
7. Delete the finalized migrations and the AWS source in Migrate to Virtual Machines.
8. Delete both CloudFormation stacks and the GitHub identity provider on AWS.
9. List what is left on both clouds, then unlink billing or delete the project.

The servers, databases and VPN are billed by the hour, so do this soon after each session.

---

## 🚧 Known Limitations

These are lab choices, made to keep the cost low.

| In this lab | In production |
|---|---|
| HTTP on one address, for one user | HTTPS with a load balancer, a certificate and Cloud Armor |
| One server for each tier, in one zone | Two or more servers across zones |
| Single-zone database, 1 day of backups on RDS | High availability, longer backups and tested restores |
| Deletion protection off | On, with a final backup before the old side is deleted |
| Small data, so the first copy is quick | Migration in groups, with test runs and a measured cutover time |
| No approval step in the pipeline | Reviewed pull requests and an approval before apply |
| Old environment deleted the same day | Kept for some days or weeks as a safety net |

After the cutover, the page on Google Cloud was opened through a private IAP tunnel. A real move would also switch a public DNS name or a load balancer.

---

## 📖 Glossary

| Term | Meaning |
|---|---|
| **Rehost, lift and shift** | Move a server as it is, without rebuilding the application |
| **Landing zone** | The prepared network and security base that receives the workloads |
| **Replication** | Copying data again and again, so the target stays up to date |
| **Test clone** | A trial copy of a server that does not affect the original |
| **Full dump** | The first copy of all existing rows |
| **CDC, change data capture** | After the full dump, only new changes are sent |
| **pglogical** | The PostgreSQL extension that sends the changes |
| **Promote** | Turn the copy into an independent main database |
| **Cutover** | The planned moment when users move to the new environment |
| **Finalize** | Close a server migration and delete its working copies |
| **HA VPN** | Google's VPN with two gateway addresses, so one failure does not cut the connection |
| **BGP and ASN** | How routers tell each other which networks they can reach. Each side has its own number |
| **Private Service Connect** | A private connection to one service, without joining two networks |
| **Network attachment** | The door that lets a Google service send traffic into your network |
| **OIDC, Workload Identity Federation** | A cloud trusts a short-lived token instead of a stored key |
| **Stateless** | A server that holds no data of its own, so it can be replaced at any time |

---

## 📸 Screenshots

The full set covers every step, from the empty project to the deleted one:

| Folder | What it shows |
|---|---|
| [`docs/snapshots/gcp/`](docs/snapshots/gcp/) | Project setup, identities, network, firewall and DNS |
| [`docs/snapshots/aws/`](docs/snapshots/aws/) | The AWS environment, the VPN from the AWS side, and the rollback rehearsal |
| [`docs/snapshots/github/`](docs/snapshots/github/) | Every plan, apply and destroy run |
| [`docs/snapshots/gcp/migration-center/`](docs/snapshots/gcp/migration-center/) | Discovery import, assets, preferences and cost reports |
| [`docs/snapshots/gcp/migrate-to-vms/`](docs/snapshots/gcp/migrate-to-vms/) | Replication, test clones and finalizing |
| [`docs/snapshots/gcp/vpn/`](docs/snapshots/gcp/vpn/) | Tunnels, BGP and the path check |
| [`docs/snapshots/gcp/database/`](docs/snapshots/gcp/database/) | Database logins and the first replicated order |
| [`docs/snapshots/gcp/database-migration/`](docs/snapshots/gcp/database-migration/) | The migration job, from the first form to the running copy |
| [`docs/snapshots/gcp/cutover/`](docs/snapshots/gcp/cutover/) | The cutover, minute by minute |
| [`docs/snapshots/gcp/cleanup/`](docs/snapshots/gcp/cleanup/) | Deletion and the final leftover check |

The most important ones are below. Click a section to open it.

<details>
<summary><b>🌱 Landing zone and AWS source</b></summary>

**VPC networks**

![VPC networks](docs/snapshots/gcp/09-vpc-networks.png)

**Firewall rules**

![Firewall rules](docs/snapshots/gcp/10-firewall-rules.png)

**EC2 instances**

![EC2 instances](docs/snapshots/aws/02-ec2-instances.png)

**RDS database**

![RDS database](docs/snapshots/aws/03-rds-database.png)

**App running on AWS**

![App running on AWS](docs/snapshots/aws/08-app-running-on-aws.png)

</details>

<details>
<summary><b>🔎 Discovery and cost</b></summary>

**Assets servers**

![Assets servers](docs/snapshots/gcp/migration-center/15-assets-servers.png)

**Assets databases**

![Assets databases](docs/snapshots/gcp/migration-center/16-assets-databases.png)

**Compare cost summary**

![Compare cost summary](docs/snapshots/gcp/migration-center/54-compare-cost-summary.png)

</details>

<details>
<summary><b>💻 Server replication and test clones</b></summary>

**First sync**

![First sync](docs/snapshots/gcp/migrate-to-vms/09-first-sync.png)

**Both servers active**

![Both servers active](docs/snapshots/gcp/migrate-to-vms/25-both-servers-active.png)

**Test clone completed**

![Test clone completed](docs/snapshots/gcp/migrate-to-vms/21-test-clone-completed.png)

**Web clone page**

![Web clone page](docs/snapshots/gcp/migrate-to-vms/22-web-clone-page.png)

**Windows clone checks**

![Windows clone checks](docs/snapshots/gcp/migrate-to-vms/34-windows-clone-checks.png)

</details>

<details>
<summary><b>🔗 VPN between the clouds</b></summary>

**Four tunnels**

![Four tunnels](docs/snapshots/gcp/vpn/02-four-tunnels.png)

**Cloud router**

![Cloud router](docs/snapshots/gcp/vpn/03-cloud-router.png)

**VPN check complete**

![VPN check complete](docs/snapshots/gcp/vpn/01-vpn-check-complete.png)

**VPN connections**

![VPN connections](docs/snapshots/aws/16-vpn-connections.png)

</details>

<details>
<summary><b>💾 Database replication</b></summary>

**Test success**

![Test success](docs/snapshots/gcp/database-migration/07-test-success.png)

**Job running CDC**

![Job running CDC](docs/snapshots/gcp/database-migration/09-job-running-cdc.png)

**Order 208 on AWS**

![Order 208 on AWS](docs/snapshots/aws/25-order-208-on-aws.png)

**Order 208 in Cloud SQL**

![Order 208 in Cloud SQL](docs/snapshots/gcp/database/02-order-208-in-cloud-sql.png)

</details>

<details>
<summary><b>⏱ Cutover</b></summary>

**AWS 208 orders**

![AWS 208 orders](docs/snapshots/gcp/cutover/02-aws-208-orders.png)

**Cloud SQL 208 orders**

![Cloud SQL 208 orders](docs/snapshots/gcp/cutover/03-cloud-sql-208-orders.png)

**Promotion completed**

![Promotion completed](docs/snapshots/gcp/cutover/08-promotion-completed.png)

**Cutting over**

![Cutting over](docs/snapshots/gcp/cutover/13-cutting-over.png)

**Cut over completed**

![Cut over completed](docs/snapshots/gcp/cutover/15-cut-over-completed.png)

**All tiers on Google Cloud**

![All tiers on Google Cloud](docs/snapshots/gcp/cutover/17-all-tiers-on-google-cloud.png)

**New servers running**

![New servers running](docs/snapshots/gcp/cutover/20-new-servers-running.png)

</details>

<details>
<summary><b>🔁 Keyless CI/CD</b></summary>

**Workload identity pool**

![Workload identity pool](docs/snapshots/gcp/06-workload-identity-pool.png)

**Identity providers**

![Identity providers](docs/snapshots/aws/12-identity-providers.png)

**Landing zone apply**

![Landing zone apply](docs/snapshots/github/05-landing-zone-apply.png)

**VPN apply**

![VPN apply](docs/snapshots/github/10-vpn-apply.png)

</details>

<details>
<summary><b>🧹 Clean-up</b></summary>

**Finalized**

![Finalized](docs/snapshots/gcp/migrate-to-vms/38-finalized.png)

**VPN destroyed**

![VPN destroyed](docs/snapshots/github/16-vpn-destroyed.png)

**AWS source destroyed**

![AWS source destroyed](docs/snapshots/github/17-aws-source-destroyed.png)

**Landing zone destroyed**

![Landing zone destroyed](docs/snapshots/github/19-landing-zone-destroyed.png)

**Leftover check**

![Leftover check](docs/snapshots/gcp/cleanup/02-leftover-check.png)

**Project deleted**

![Project deleted](docs/snapshots/gcp/cleanup/03-project-deleted.png)

</details>

---

## 📁 Repository Layout

```text
.
├── README.md                          # this page
├── README-initial.md                  # the first, shorter README
├── .github/
│   ├── workflows/terraform.yml        # check, plan, apply and destroy
│   └── plan_summary.py                # short summary for the public log
├── app/                               # the orders application
│   ├── web/                           # page and setup of the Nginx server
│   ├── api/                           # API and setup of the Windows server
│   └── db/                            # schema, source preparation, app login
├── bootstrap/
│   ├── gcp.sh                         # one-time keyless setup for Google Cloud
│   ├── aws-github-oidc.yaml           # one-time keyless setup for AWS (CloudFormation)
│   ├── aws-m2vm-role.yaml             # AWS role for the server migration (CloudFormation)
│   ├── m2vm-aws.sh                    # connects the server migration to AWS, no access key
│   ├── check-vpn.sh                   # checks tunnels, routes and the database path
│   ├── database.sh                    # prepares the database copy
│   └── cutover.sh                     # checks, private names and final test
├── terraform/
│   ├── gcp-landing-zone/              # network, firewall, identities and DNS
│   ├── aws-source/                    # the source environment on AWS
│   ├── aws-vpn/                       # HA VPN between the two clouds
│   └── gcp-database/                  # Cloud SQL and its private connections
└── docs/
    ├── images/                        # architecture diagram (PNG and SVG)
    └── snapshots/                     # screenshots of every step
```

---

<div align="center">

**Maintained by [Bikram Singh](https://github.com/bikram-singh)** · GCP Infrastructure and DevOps Lead

*Migration Center · Migrate to VMs · Database Migration Service · Cloud SQL · HA VPN · Terraform · GitHub Actions · OIDC*

</div>
