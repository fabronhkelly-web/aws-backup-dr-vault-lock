# ---------- The "production" workload we protect: one server and one database table ----------
data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

resource "aws_iam_role" "server" {
  name = "dr-lab-server"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "ec2.amazonaws.com" }, Action = "sts:AssumeRole" }]
  })
}

resource "aws_iam_role_policy_attachment" "server_ssm" {
  role       = aws_iam_role.server.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "server" {
  name = "dr-lab-server"
  role = aws_iam_role.server.name
}

# ---------- Network ----------
# The lab brings its own small VPC instead of using the default VPC: in this account the default subnets
# assign no public IPs, so a server there could never reach Systems Manager (found in the golden AMI project).
# The server gets a public IP for outbound HTTPS to SSM only; the security group still has ZERO inbound rules.
data "aws_ec2_instance_type_offerings" "app" {
  location_type = "availability-zone"
  filter {
    name   = "instance-type"
    values = ["t3.micro"]
  }
}

resource "aws_vpc" "lab" {
  cidr_block           = "10.30.0.0/16"
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = "dr-lab-vpc" }
}

resource "aws_internet_gateway" "lab" {
  vpc_id = aws_vpc.lab.id
  tags   = { Name = "dr-lab-igw" }
}

resource "aws_subnet" "lab" {
  vpc_id                  = aws_vpc.lab.id
  cidr_block              = "10.30.1.0/24"
  availability_zone       = sort(data.aws_ec2_instance_type_offerings.app.locations)[0]
  map_public_ip_on_launch = true # the RESTORED server lands here too, so it can also reach SSM
  tags                    = { Name = "dr-lab-subnet" }
}

resource "aws_route_table" "lab" {
  vpc_id = aws_vpc.lab.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.lab.id
  }
  tags = { Name = "dr-lab-rt" }
}

resource "aws_route_table_association" "lab" {
  subnet_id      = aws_subnet.lab.id
  route_table_id = aws_route_table.lab.id
}

resource "aws_security_group" "server" {
  name        = "dr-lab-server-no-inbound"
  description = "No inbound; access via Session Manager"
  vpc_id      = aws_vpc.lab.id
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_instance" "app" {
  ami                    = data.aws_ssm_parameter.al2023.value
  instance_type          = "t3.micro"
  subnet_id              = aws_subnet.lab.id
  iam_instance_profile   = aws_iam_instance_profile.server.name
  vpc_security_group_ids = [aws_security_group.server.id]
  depends_on             = [aws_route_table_association.lab]

  metadata_options {
    http_tokens = "required"
  }

  root_block_device {
    volume_size = 8
    volume_type = "gp3"
    encrypted   = true
  }

  # "Business data" we will prove survives a restore.
  # Written ONCE: a restored server is a new instance, so cloud-init runs this script again on it.
  # Without the guard it would overwrite the restored files with new data, and the checksum test
  # would pass while proving nothing.
  user_data = <<-EOT
    #!/bin/bash
    if [ -f /data/proof.txt ]; then
      echo "Restored server: /data already present, leaving it untouched" >> /var/log/dr-lab-boot.log
      exit 0
    fi
    mkdir -p /data
    echo "DR proof file - written $(date -u +%Y-%m-%dT%H:%M:%SZ) on $(hostname)" > /data/proof.txt
    for i in 1 2 3 4 5; do echo "record $i $(uuidgen)" >> /data/records.txt; done
    sha256sum /data/records.txt > /data/records.sha256
  EOT

  tags = {
    Name   = "dr-lab-app"
    backup = "daily"
  }
}

resource "aws_dynamodb_table" "orders" {
  name         = "dr-orders"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "order_id"
  attribute {
    name = "order_id"
    type = "S"
  }
  tags = { backup = "daily" }
}

resource "aws_dynamodb_table_item" "orders" {
  for_each   = { "1001" = "Body armor plates", "1002" = "Radio batteries", "1003" = "MRE cases" }
  table_name = aws_dynamodb_table.orders.name
  hash_key   = aws_dynamodb_table.orders.hash_key
  item = jsonencode({
    order_id = { S = each.key }
    item     = { S = each.value }
  })
}
