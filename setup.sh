#!/bin/bash
# Ask a few questions, show a cost estimate, then run Terraform.
#   ./setup.sh             estimate and deploy (Terraform asks before creating anything)
#   ./setup.sh --dry-run   estimate only
set -euo pipefail
cd "$(dirname "$0")"

dry_run=false
case "${1:-}" in
  "") ;;
  --dry-run) dry_run=true ;;
  *) echo "Usage: $0 [--dry-run]" >&2; exit 2 ;;
esac

# Approximate us-east-1 on-demand prices in USD. Check AWS pricing for current numbers.
types=(t3a.medium t3a.large t3a.xlarge t4g.medium t4g.large t4g.xlarge m5.large)
specs=("2 vCPU, 4 GB" "2 vCPU, 8 GB" "4 vCPU, 16 GB" "2 vCPU, 4 GB, ARM" "2 vCPU, 8 GB, ARM" "4 vCPU, 16 GB, ARM" "2 vCPU, 8 GB, steady CPU")
hourly=(0.0376 0.0752 0.1504 0.0336 0.0672 0.1344 0.096)
ip_hourly=0.005       # public IPv4 address, while running
disk_monthly=0.08     # gp3, per GB
snapshot_monthly=0.05 # per GB stored

ask() { # ask <prompt> <default>
  local reply
  read -r -p "$1 [$2]: " reply || { echo >&2; echo "No input." >&2; exit 1; }
  echo "${reply:-$2}"
}

ask_number() { # ask_number <prompt> <default> <min> <max>
  local n
  while true; do
    n=$(ask "$1" "$2") || exit 1
    if [[ $n =~ ^(0|[1-9][0-9]{0,3})$ ]] && ((n >= $3 && n <= $4)); then
      echo "$n"
      return
    fi
    echo "Enter a whole number from $3 to $4." >&2
  done
}

echo "Instance types:"
for i in "${!types[@]}"; do
  printf '  %d) %-11s %-26s $%s/hr\n' $((i + 1)) "${types[i]}" "${specs[i]}" "${hourly[i]}"
done
choice=$(ask_number "Choose a number" 2 1 ${#types[@]})
instance_type=${types[choice - 1]}
price=${hourly[choice - 1]}

while true; do
  region=$(ask "AWS region" us-east-1)
  [[ $region =~ ^[a-z]{2}-[a-z]+-[0-9]$ ]] && break
  echo "That does not look like a region, for example us-west-2." >&2
done

disk=$(ask_number "Disk size in GB" 32 8 1000)
hours=$(ask_number "Hours per month you expect to run it" 100 1 744)

while true; do
  answer=$(ask "Daily snapshots, keeping 14? (y/n)" y)
  case ${answer,,} in
    y | yes) snapshots=true; break ;;
    n | no) snapshots=false; break ;;
  esac
done

while true; do
  idle=$(ask_number "Stop after how many idle minutes (0 = never)" 60 0 1440)
  ((idle == 0 || idle >= 15)) && break
  echo "Use 0, or at least 15." >&2
done

awk -v h="$hours" -v p="$price" -v ip="$ip_hourly" -v gb="$disk" -v d="$disk_monthly" \
    -v s="$snapshot_monthly" -v snap="$snapshots" 'BEGIN {
  compute = h * p; address = h * ip; storage = gb * d; backup = snap == "true" ? gb * s : 0
  printf "\nRough monthly cost\n"
  printf "  compute    $%8.2f\n  public IP  $%8.2f\n  disk       $%8.2f\n", compute, address, storage
  printf "  snapshots  $%8.2f  (varies with how much data changes)\n", backup
  printf "  total      $%8.2f\n\n", compute + address + storage + backup
}'

$dry_run && exit 0

for tool in terraform aws; do
  command -v "$tool" >/dev/null || { echo "Install $tool first." >&2; exit 1; }
done
aws sts get-caller-identity >/dev/null 2>&1 || { echo "AWS credentials not working. Run 'aws configure'." >&2; exit 1; }

# Changing region with a live deployment would leave the old machine running and untracked.
if [ -s terraform.tfstate ] && [ -f terraform.tfvars ] && grep -q '"type":' terraform.tfstate; then
  old_region=$(sed -n 's/^region *= *"\(.*\)"/\1/p' terraform.tfvars)
  if [ -n "$old_region" ] && [ "$old_region" != "$region" ]; then
    echo "A devbox already exists in $old_region. Run 'terraform destroy' before changing region." >&2
    exit 1
  fi
fi

cat > terraform.tfvars <<EOF
region           = "$region"
instance_type    = "$instance_type"
disk_gb          = $disk
enable_snapshots = $snapshots
idle_minutes     = $idle
EOF

terraform init
terraform apply
