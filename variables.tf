variable "region" {
  description = "AWS region"
  type        = string
  default     = "us-east-1"
}

variable "instance_type" {
  description = "EC2 instance type"
  type        = string
  default     = "t3a.large"

  validation {
    condition     = contains(["t3a.medium", "t3a.large", "t3a.xlarge", "t4g.medium", "t4g.large", "t4g.xlarge", "m5.large"], var.instance_type)
    error_message = "instance_type must be one of the types offered by setup.sh."
  }
}

variable "disk_gb" {
  description = "Size of the disk in GB"
  type        = number
  default     = 32

  validation {
    condition     = var.disk_gb >= 8 && var.disk_gb <= 1000 && floor(var.disk_gb) == var.disk_gb
    error_message = "disk_gb must be a whole number from 8 to 1000."
  }
}

variable "enable_snapshots" {
  description = "Take a daily snapshot and keep 14"
  type        = bool
  default     = true
}

variable "idle_minutes" {
  description = "Stop the machine after this many idle minutes (0 turns this off)"
  type        = number
  default     = 60

  validation {
    condition     = var.idle_minutes == 0 || var.idle_minutes >= 15
    error_message = "idle_minutes must be 0 or at least 15."
  }
}
