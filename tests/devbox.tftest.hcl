# Runs against a fake AWS provider: no account and no cost.
mock_provider "aws" {}

override_data {
  target = data.aws_ssm_parameter.ami
  values = { value = "ami-00000000000000000" }
}

run "secure_defaults" {
  command = plan

  assert {
    condition     = aws_instance.devbox.root_block_device[0].encrypted
    error_message = "disk must be encrypted"
  }
  assert {
    condition     = aws_instance.devbox.metadata_options[0].http_tokens == "required"
    error_message = "IMDSv2 must be required"
  }
  assert {
    condition     = length(aws_dlm_lifecycle_policy.snapshots) == 1
    error_message = "snapshots are on by default"
  }
  assert {
    condition     = strcontains(aws_instance.devbox.user_data, "devbox-idle-shutdown 60")
    error_message = "idle shutdown must be installed"
  }
}

run "options_off" {
  command = plan

  variables {
    enable_snapshots = false
    idle_minutes     = 0
    instance_type    = "t4g.medium"
  }

  assert {
    condition     = length(aws_dlm_lifecycle_policy.snapshots) == 0
    error_message = "snapshots should be off"
  }
  assert {
    condition     = !strcontains(aws_instance.devbox.user_data, "systemctl")
    error_message = "idle shutdown should not be installed"
  }
  assert {
    condition     = endswith(data.aws_ssm_parameter.ami.name, "arm64")
    error_message = "ARM types need the ARM image"
  }
}

run "rejects_bad_input" {
  command = plan

  variables {
    disk_gb       = 2
    idle_minutes  = 3
    instance_type = "p5.48xlarge"
  }

  expect_failures = [var.disk_gb, var.idle_minutes, var.instance_type]
}
