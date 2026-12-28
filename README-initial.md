<div align="center">

# AWS to GCP Migration

**Moving a live three-tier application from AWS to Google Cloud with Google's own migration services**

![Status](https://img.shields.io/badge/status-completed-brightgreen)
![Terraform](https://img.shields.io/badge/Terraform-1.9-7B42BC?logo=terraform&logoColor=white)
![Google Cloud](https://img.shields.io/badge/Google%20Cloud-asia--south1-4285F4?logo=googlecloud&logoColor=white)
![AWS](https://img.shields.io/badge/AWS-ap--south--1-232F3E)
![CI](https://img.shields.io/badge/CI-keyless%20OIDC-2088FF?logo=githubactions&logoColor=white)

</div>

## What this project does

A small orders application ran on AWS: a Linux web server, a Windows app server and a managed PostgreSQL database. This project moved all three to Google Cloud the way an enterprise would: discover, assess, replicate, test, cut over, validate, rehearse a rollback and decommission.

The application page shows where each tier is running, so the move from AWS to Google Cloud is visible on screen.

**Everything was destroyed after the demo.** This repository keeps the code and the screenshots.

## Result

| | 28 December 2026 |
|---|---|
| Downtime | 52 minutes |
| Orders lost | 0 (208 before, 208 after, and the next one was 209) |
| Changes to the application | None |
| Public addresses on the migrated servers | None |
| Rollback rehearsal | Old environment back in under 10 minutes |
| Left running afterwards | Nothing |

**Before, on AWS**

![The application with all three tiers on AWS](docs/snapshots/aws/09-orders-placed-on-aws.png)

**After, on Google Cloud**

![The application with all three tiers on Google Cloud, with order 209](docs/snapshots/gcp/cutover/19-order-209-on-google-cloud.png)

## Architecture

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

| Tier | AWS source | Google Cloud target | Migration service |
|---|---|---|---|
| Web | EC2 `t3.micro`, Ubuntu 24.04, Nginx | Compute Engine | Migrate to Virtual Machines |
| App | EC2 `t3.small`, Windows Server 2022, IIS | Compute Engine | Migrate to Virtual Machines |
| Database | RDS PostgreSQL 16, `db.t4g.micro` | Cloud SQL for PostgreSQL 16 | Database Migration Service |

## Progress

- [x] **1. Landing zone:** VPC, subnets, firewall, VM identities, private DNS
- [x] **2. AWS source:** the application running on AWS
- [x] **3. Discover and assess:** Migration Center
- [x] **4. Replicate the VMs:** and run a test clone
- [x] **5. Connect the clouds:** HA VPN with BGP
- [x] **6. Replicate the database:** continuous replication to Cloud SQL
- [x] **7. Cut over:** database, VMs, then DNS
- [x] **8. Validate, rehearse a rollback, decommission**

## Security

- **No stored cloud keys in the pipeline.** GitHub Actions uses Workload Identity Federation for Google Cloud and an OIDC role for AWS.
- **Separate identities** for plan (read-only) and apply. Apply is trusted only from the `lab-apply` environment.
- **No open SSH or RDP.** Administration goes through AWS Session Manager and Google Cloud IAP.
- **Small public surface.** On AWS, only the web page accepts traffic from the internet, and only from one address. The Google Cloud VMs had no external IP.
- **Firewall rules by identity.** On Google Cloud, rules target VM service accounts instead of network tags.
- **Database passwords stay out of Terraform state.** RDS and the Windows VM create them and keep them in Secrets Manager.

This is a lab, so some production settings are off to save cost, such as Multi-AZ and deletion protection on RDS.

## Networks

| Network | Range |
|---|---|
| AWS source VPC | `10.20.0.0/16` |
| Google Cloud web, app, database, replication | `10.50.0.0/24`, `10.50.1.0/24`, `10.50.2.0/24`, `10.50.3.0/24` |

Both clouds use the same private DNS zone name, `shopdemo.internal`. The servers find each other by name, so they need no address changes after the move.

## Repository

```text
app/                         The orders application: web page, API and database schema
bootstrap/gcp.sh             One-time keyless setup for Google Cloud
bootstrap/aws-github-oidc.yaml   One-time keyless setup for AWS (CloudFormation)
terraform/gcp-landing-zone/  Google Cloud network, firewall, identities and DNS
terraform/aws-source/        The source environment on AWS
terraform/aws-vpn/           HA VPN between the two clouds
bootstrap/check-vpn.sh       Checks the tunnels, routes and database path
terraform/gcp-database/      Cloud SQL and its private connections
bootstrap/database.sh        Prepares the database copy
bootstrap/cutover.sh         Checks, private names and final test for the cutover
bootstrap/aws-m2vm-role.yaml     AWS role for the server migration (CloudFormation)
bootstrap/m2vm-aws.sh        Connects the server migration to AWS with no access key
docs/snapshots/              Screenshots of every step, by cloud and tool
.github/workflows/           Plan, apply and destroy from GitHub Actions
```

## How to run it

1. **Google Cloud, in Cloud Shell:** `bash bootstrap/gcp.sh <project-id> <monthly-budget>`
2. **AWS, in the console:** create a CloudFormation stack from `bootstrap/aws-github-oidc.yaml`
3. **GitHub, repository secrets:**

   | Secret | Value |
   |---|---|
   | `GCP_PROJECT_NUMBER` | Printed by the Google Cloud setup |
   | `AWS_ACCOUNT_ID` | Shown in the CloudFormation outputs |
   | `MY_IP` | Your public IPv4 address, without `/32` |

4. **GitHub Actions:** run the **terraform** workflow. Choose the stack, then `plan`, then `apply`.

To use this in your own accounts, change the project ID, repository name and owner ID in `bootstrap/` and in the workflow file.

## Clean up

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

## Author

**Bikram Singh**, GCP Infrastructure and DevOps Lead · [GitHub](https://github.com/bikram-singh)
