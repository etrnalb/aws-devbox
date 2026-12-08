output "instance_id" {
  value = aws_instance.devbox.id
}

output "connect" {
  value = "aws ssm start-session --region ${var.region} --target ${aws_instance.devbox.id}"
}

output "start_again" {
  value = "aws ec2 start-instances --region ${var.region} --instance-ids ${aws_instance.devbox.id}"
}
