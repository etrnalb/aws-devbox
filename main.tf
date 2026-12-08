terraform {
  required_version = ">= 1.7"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = var.region

  default_tags {
    tags = { Project = "devbox" }
  }
}

locals {
  arch = startswith(var.instance_type, "t4g.") ? "arm64" : "x86_64"
}

# Latest Amazon Linux 2023. It ships with the Session Manager agent.
data "aws_ssm_parameter" "ami" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-${local.arch}"
}

# ---- Network: outbound only ----

resource "aws_vpc" "devbox" {
  cidr_block           = "10.20.0.0/16"
  enable_dns_hostnames = true
  tags                 = { Name = "devbox" }
}

resource "aws_internet_gateway" "devbox" {
  vpc_id = aws_vpc.devbox.id
}

resource "aws_subnet" "devbox" {
  vpc_id     = aws_vpc.devbox.id
  cidr_block = "10.20.1.0/24"
}

resource "aws_route_table" "devbox" {
  vpc_id = aws_vpc.devbox.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.devbox.id
  }
}

resource "aws_route_table_association" "devbox" {
  subnet_id      = aws_subnet.devbox.id
  route_table_id = aws_route_table.devbox.id
}

# No ingress rules: nothing on the internet can open a connection to the machine.
resource "aws_security_group" "devbox" {
  name_prefix = "devbox-"
  description = "Devbox, outbound only"
  vpc_id      = aws_vpc.devbox.id
}

resource "aws_vpc_security_group_egress_rule" "all" {
  security_group_id = aws_security_group.devbox.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

# ---- Permissions: only what Session Manager needs ----

resource "aws_iam_role" "devbox" {
  name_prefix = "devbox-"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.devbox.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "devbox" {
  name_prefix = "devbox-"
  role        = aws_iam_role.devbox.name
}

# ---- The machine ----

resource "aws_instance" "devbox" {
  ami                         = data.aws_ssm_parameter.ami.value
  instance_type               = var.instance_type
  subnet_id                   = aws_subnet.devbox.id
  vpc_security_group_ids      = [aws_security_group.devbox.id]
  iam_instance_profile        = aws_iam_instance_profile.devbox.name
  associate_public_ip_address = true # for outbound traffic only

  # "shutdown" inside the machine stops it. It does not delete it.
  instance_initiated_shutdown_behavior = "stop"

  user_data = templatefile("${path.module}/user_data.sh.tftpl", {
    idle_minutes = var.idle_minutes
    idle_script  = file("${path.module}/idle-shutdown.sh")
  })

  metadata_options {
    http_tokens = "required" # IMDSv2 only
  }

  root_block_device {
    volume_type = "gp3"
    volume_size = var.disk_gb
    encrypted   = true
    tags        = { Name = "devbox", DevboxSnapshot = aws_vpc.devbox.id }
  }

  tags = { Name = "devbox" }

  lifecycle {
    # A newer image must not replace the machine and erase its disk.
    ignore_changes = [ami]
  }

  depends_on = [aws_route_table_association.devbox, aws_iam_role_policy_attachment.ssm]
}

# ---- Daily snapshots, 14 kept ----

resource "aws_iam_role" "snapshots" {
  count       = var.enable_snapshots ? 1 : 0
  name_prefix = "devbox-dlm-"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "dlm.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "snapshots" {
  count      = var.enable_snapshots ? 1 : 0
  role       = aws_iam_role.snapshots[0].name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSDataLifecycleManagerServiceRole"
}

resource "aws_dlm_lifecycle_policy" "snapshots" {
  count              = var.enable_snapshots ? 1 : 0
  description        = "devbox daily snapshots"
  execution_role_arn = aws_iam_role.snapshots[0].arn
  state              = "ENABLED"

  policy_details {
    resource_types = ["VOLUME"]
    target_tags    = { DevboxSnapshot = aws_vpc.devbox.id }

    schedule {
      name      = "daily"
      copy_tags = true

      create_rule {
        interval      = 24
        interval_unit = "HOURS"
        times         = ["08:00"] # UTC
      }

      retain_rule {
        count = 14
      }
    }
  }

  depends_on = [aws_iam_role_policy_attachment.snapshots]
}
