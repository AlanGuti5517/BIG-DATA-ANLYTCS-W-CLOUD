# Strata – Cloud Application & Multi-Cloud Terraform

**Course:** Big Data Analytics with Cloud – Final Project
**Student:** _your name here_

This repo has my semester app, **Strata**, plus Terraform to host it on three clouds:

| Cloud | Folder | Status |
|---|---|---|
| Microsoft Azure | `terraform/azure/` | Deploy target (see [Azure deployment notes](#azure-deployment-notes)) |
| Amazon Web Services | `terraform/aws/` | Written, **not deployed** (as the assignment allows) |
| Google Cloud Platform | `terraform/gcp/` | Written, **not deployed** (as the assignment allows) |

---

## 1. The app

**Strata** is a falling-block puzzle game with a geology theme. You drop stone blocks (hematite, quartz, malachite and others) into a quarry well. A full row clears, and every 10 cleared lines takes you one geologic era deeper (Holocene → Pleistocene → … → Precambrian).

- **Source:** `strata/index.html`. The whole game is one file: HTML, CSS and vanilla JavaScript, with no frameworks and no build step.
- **Controls:** ← → move, ↓ soft drop, ↑ / X rotate, Z rotate back, Space hard drop, C hold, P pause. On-screen buttons appear on touch screens.
- **Data:** the only data saved is the player's best score, kept in the browser's `localStorage`. There is **no backend server and no database**.
- **External dependency:** Google Fonts (loaded from fonts.googleapis.com).

**Run it locally:** open `strata/index.html` in a browser, or run `python -m http.server` inside `strata/` and go to http://localhost:8000.

### Why this shapes the cloud design

Strata is a **static site**, so it doesn't need virtual machines, containers, App Service or a database. Each cloud has a cheap object-storage service that can serve files straight to browsers, and I used that on all three. A VM would cost more and add patching and scaling work for no benefit.

---

## 2. Architecture on each cloud

```
AZURE   Browser --HTTPS--> Storage Account static website ($web container) --> index.html

AWS     Browser --HTTPS--> CloudFront CDN --(OAC, private)--> S3 bucket --> index.html

GCP     Browser --HTTPS--> Cloud Storage bucket (public-read website) --> index.html
        optional: Browser --> Global Load Balancer + Cloud CDN --> same bucket
```

| Concept | Azure | AWS | GCP |
|---|---|---|---|
| Store the file | Storage Account (`$web` container) | S3 bucket | Cloud Storage bucket |
| Public endpoint | `*.web.core.windows.net` | CloudFront `*.cloudfront.net` | `storage.googleapis.com/<bucket>` |
| HTTPS | Built in | CloudFront default cert | Built in (CDN option: needs a domain) |
| CDN / edge caching | Azure Front Door (not used, to save cost) | CloudFront (included) | Cloud CDN (optional flag) |
| Who can read the storage | `$web` is public, the rest is private | Bucket is **private**, only our CloudFront can read it | Objects are public-read (`allUsers` → objectViewer) |
| Grouping / cleanup | Resource group | Tags (`Project = strata`) | Labels + project |
| Unique names | `random_string` suffix | `random_id` suffix | `random_id` suffix |

**Design choices worth pointing out**

- **AWS keeps the bucket fully private.** Public S3 websites are HTTP-only and AWS now discourages them. CloudFront with **Origin Access Control (OAC)** gives free HTTPS, and the bucket policy only lets *our* distribution (matched by `AWS:SourceArn`) read objects.
- **The GCP CDN load balancer is off by default** (`enable_cdn_load_balancer = false`). It's GCP's equivalent of CloudFront, but a global forwarding rule costs roughly $18/month even with no traffic, which would use up student credits. Setting the flag to `true` creates it, using `count`.
- **The app file is uploaded by Terraform** on every cloud (`aws_s3_object`, `google_storage_bucket_object`, `azurerm_storage_blob`). Each tracks the file's MD5 hash, so editing `index.html` and running `terraform apply` re-uploads it. One command deploys both the infrastructure and the app.
- **`Cache-Control: no-cache`** on `index.html`, so players always get the newest version.
- **`force_destroy = true`** on the buckets, so `terraform destroy` removes everything and nothing keeps charging credits.
- **Variables and outputs** in separate files, plus a `terraform.tfvars.example` in each folder. No secrets or account IDs are hard-coded, and `.gitignore` keeps state files and real `.tfvars` out of Git.

---

## 3. Repository layout

```
.
├── README.md
├── .gitignore                    # keeps Terraform state / tfvars out of Git
├── strata/
│   └── index.html                # the app
└── terraform/
    ├── azure/   main.tf  variables.tf  outputs.tf  terraform.tfvars.example
    ├── aws/     main.tf  variables.tf  outputs.tf  terraform.tfvars.example
    └── gcp/     main.tf  variables.tf  outputs.tf  terraform.tfvars.example
```

Each `main.tf` is heavily commented to explain what each resource does and why.

---

## 4. How to deploy

Prerequisite: [Terraform](https://developer.hashicorp.com/terraform/install) 1.5 or newer, plus the CLI for the cloud you're using. Every folder works the same way:

```bash
cd terraform/<cloud>
cp terraform.tfvars.example terraform.tfvars   # then edit the values
terraform init      # download the provider plugins
terraform plan      # preview what will be created
terraform apply     # create it; prints website_url at the end
terraform destroy   # tear it all down when finished
```

### Azure (deploy target)
```bash
az login
az account show --query id -o tsv        # copy this into subscription_id
cd terraform/azure && terraform init && terraform apply
```
Open the `website_url` output.

### AWS (written only)
```bash
aws configure                            # access key + secret, region us-east-1
cd terraform/aws && terraform init && terraform apply
```
CloudFront takes about 5–15 minutes to go live after `apply`. After changing the app:
`aws cloudfront create-invalidation --distribution-id <id> --paths "/*"`.

### GCP (written only)
```bash
gcloud auth application-default login
cd terraform/gcp && terraform init && terraform apply -var="project_id=<your-project-id>"
```

---

## 5. Azure deployment notes

<!-- EDIT THIS SECTION to match what actually happened for you. -->
- [ ] Deployed successfully. URL: `https://__________.z13.web.core.windows.net`
- [ ] Could not deploy because: ____________________________

Common Azure for Students issues and fixes:
- **`RequestDisallowedByPolicy`:** student subscriptions only allow certain regions. Change `location` to another region (for example `eastus2`, `centralus`, `westus2`).
- **`MissingSubscriptionRegistration` for Microsoft.Storage:** run `az provider register --namespace Microsoft.Storage`, wait a minute, then apply again.
- **"subscription ID could not be determined":** set `subscription_id` in `terraform.tfvars`, or `export ARM_SUBSCRIPTION_ID=...`.

- [ ] Torn down with `terraform destroy` after taking screenshots, so credits aren't used.

---

## 6. Known gaps / what might not work

I couldn't deploy to AWS or GCP, so these files haven't been tested with a real `terraform apply` or `terraform validate`. I checked that they're valid HCL. Here is where I'd expect problems:

1. **Provider versions.** The files pin `aws ~> 5.0`, `google ~> 6.0` and `azurerm ~> 4.0`. Newer major versions sometimes rename arguments. For example, newer azurerm versions may warn that `storage_account_name` / `storage_container_name` on `azurerm_storage_blob` are deprecated in favor of a container ID. That's a warning, not an error.
2. **GCP organization policy.** If the GCP project belongs to a school or company organization with "Domain restricted sharing", granting `allUsers` read access will fail. The fix is an org-policy exception, or serving through the load balancer.
3. **GCP load-balancer option is HTTP only.** HTTPS on a GCP load balancer needs a domain name for the managed certificate, which I don't have. The basic `storage.googleapis.com` URL is already HTTPS.
4. **Bucket-root URLs on GCP.** Without the load balancer, the URL has to include `/index.html`. Going to the bucket root without it shows an XML listing or error, because the `website` settings only apply when using a custom domain or the load balancer.
5. **CloudFront propagation.** The AWS URL returns errors for the first several minutes after `apply`. That's normal.
6. **No custom domain / DNS** on any cloud. Adding one would mean Route 53 + ACM (AWS), Cloud DNS + a managed certificate (GCP), or a custom domain on Azure Storage/Front Door.

---

## 7. How I used AI

I used Claude (Anthropic) as an assistant for the multi-cloud part of this project:

- I gave it my GitHub repo and the assignment. It read `strata/index.html` and worked out that the app is a purely static site with no backend. That decided the whole design: object storage, not VMs.
- It generated the AWS and GCP Terraform (and an Azure version matching the same structure) with comments explaining each resource. It also wrote the first draft of this README.
- It couldn't run `terraform validate` because it had no Terraform or cloud access in its environment. That's why section 6 lists the places I'd check first.

<!-- Add your own reflection here: what you learned, what you checked or changed, what surprised you about how the three clouds differ. The instructor said this part matters. -->

**What I learned comparing the clouds:** each provider has the same basic building blocks: object storage, a CDN, identity/permissions, and a way to group resources for cleanup. The names and defaults differ. AWS makes you assemble more pieces yourself (bucket, OAC, bucket policy, distribution) but gives fine-grained control. Azure turns static hosting into one setting on a storage account. GCP sits in between: simple when public, but the CDN path goes through a full load balancer.
