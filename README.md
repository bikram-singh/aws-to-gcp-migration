<div align="center">

# AWS to GCP Migration

**Moving a live three-tier application from AWS to Google Cloud with Google's own migration services**

![Status](https://img.shields.io/badge/status-in%20progress-orange)
![Terraform](https://img.shields.io/badge/Terraform-1.9-7B42BC?logo=terraform&logoColor=white)
![Google Cloud](https://img.shields.io/badge/Google%20Cloud-asia--south1-4285F4?logo=googlecloud&logoColor=white)
![AWS](https://img.shields.io/badge/AWS-ap--south--1-232F3E)
![CI](https://img.shields.io/badge/CI-keyless%20OIDC-2088FF?logo=githubactions&logoColor=white)

</div>

## What this project does

A small orders application runs on AWS: a Linux web server, a Windows app server and a managed PostgreSQL database. This project moves all three to Google Cloud the way an enterprise would: discover, assess, replicate, test, cut over, validate, rehearse a rollback and decommission.

The application page shows where each tier is running, so the move from AWS to Google Cloud is visible on screen.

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
- [ ] **8. Validate, rehearse a rollback, decommission**

## Security

- **No stored cloud keys in the pipeline.** GitHub Actions uses Workload Identity Federation for Google Cloud and an OIDC role for AWS.
- **Separate identities** for plan (read-only) and apply. Apply is trusted only from the `lab-apply` environment.
- **No open SSH or RDP.** Administration goes through AWS Session Manager and Google Cloud IAP.
- **Small public surface.** On AWS, only the web page accepts traffic from the internet, and only from one address. The Google Cloud VMs are planned with no external IP.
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

Run the same workflow with `destroy` and type the stack name to confirm. Destroy `aws-vpn` before `aws-source`, and `gcp-database` before `gcp-landing-zone`. The AWS servers, database and VPN are billed by the hour, so destroy them after each session.

## Author

**Bikram Singh**, GCP Infrastructure and DevOps Lead · [GitHub](https://github.com/bikram-singh)
