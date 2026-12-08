# AWS Devbox

A personal development machine on AWS, built with Terraform, with no open inbound ports.

## What it does
- **No SSH and no inbound rules.** You connect through AWS Systems Manager Session Manager,
  so access is controlled by IAM and there are no SSH keys to manage.
- **Encrypted disk** and IMDSv2 only.
- **Minimal instance role:** only the AWS-managed Session Manager policy.
- **Stops itself when idle:** no open session and a low load for the time you choose.
- **Daily snapshots** at 08:00 UTC, keeping 14 (optional).
- **Cost estimate** before anything is created.

## Requirements
- Terraform 1.7 or newer
- AWS CLI, configured with permission to manage EC2, VPC, IAM and Data Lifecycle Manager
- [Session Manager plugin](https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager-working-with-install-plugin.html) for the AWS CLI

## Use
```bash
./setup.sh --dry-run   # cost estimate only
./setup.sh             # deploy; Terraform asks before creating anything
```
Terraform prints the command to connect, and the one to start the machine after it stops.

## Remove it
```bash
terraform destroy
```
This **deletes the machine and its disk.** Snapshots already taken are *not* deleted and keep
costing money until you remove them in the EC2 console.

## Good to know
- A stopped machine still pays for its disk and snapshots.
- A background job that uses little CPU does not count as activity. Use `idle_minutes = 0`
  if you need it to keep running.
- Changing `idle_minutes` after the first deploy does not reconfigure a running machine.
- Switching between ARM (`t4g`) and other types needs `terraform destroy` first.
- Keep `terraform.tfstate` safe and out of git. It is how Terraform tracks what it created.

## Test
```bash
terraform init -backend=false && terraform test   # plans against a mock provider, no AWS account
bash tests/test_scripts.sh                        # idle shutdown and cost estimate
```
