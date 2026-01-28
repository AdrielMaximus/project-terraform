provider "aws" {
  region  = "us-east-1"
  profile = "default"
}

#vpc 
resource "aws_vpc" "vpc_project_public" {
  cidr_block = "10.0.0.0/16"
  enable_dns_support   = true
  enable_dns_hostnames = true
}

#subnet
resource "aws_subnet" "subnet_project_public" {
  vpc_id     = aws_vpc.vpc_project_public.id
  cidr_block = "10.0.1.0/24"
  availability_zone = "us-east-1a"
  map_public_ip_on_launch = true

  tags = {
    Name = "Project_subnet_public"
  }
}
resource "aws_subnet" "subnet_project_public_2" {
  vpc_id                  = aws_vpc.vpc_project_public.id
  cidr_block              = "10.0.2.0/24"
  availability_zone       = "us-east-1b"
  map_public_ip_on_launch = true

  tags = {
    Name = "Project_subnet_public_2"
  }
}


#gateway
resource "aws_internet_gateway" "igw" {
  vpc_id = aws_vpc.vpc_project_public.id

  tags = {
    Name = "main-igw"
  }
}

#route-table
resource "aws_route_table" "rt_project" {
  vpc_id = aws_vpc.vpc_project_public.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.igw.id
  }

  tags = {
    Name = "rt_project"
  }
}

resource "aws_route_table_association" "b" {
  subnet_id      = aws_subnet.subnet_project_public_2.id
  route_table_id = aws_route_table.rt_project.id
}

#connection sub to rt
resource "aws_route_table_association" "a" {
  subnet_id      = aws_subnet.subnet_project_public.id
  route_table_id = aws_route_table.rt_project.id
}



#alb security group
resource "aws_security_group" "alb_sg" {
  name   = "alb-sg"
  vpc_id = aws_vpc.vpc_project_public.id

  # Internet → ALB (HTTPS)
  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  # ALB → EC2 (liberar saída)
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}


#load balencer
resource "aws_lb" "test" {
  name               = "test-lb-tf"
  internal           = false
  load_balancer_type = "application"
  security_groups = [aws_security_group.alb_sg.id]
  subnets = [aws_subnet.subnet_project_public.id, aws_subnet.subnet_project_public_2.id]
  enable_deletion_protection = false

  tags = {
    Environment = "production"
  }
}





# listener

resource "aws_lb_target_group" "front_end" {
  name     = "front-end-tg"
  port     = 80
  protocol = "HTTP"
  vpc_id  = aws_vpc.vpc_project_public.id

  health_check {
    path                = "/"
    protocol            = "HTTP"
    matcher             = "200"
    interval            = 30
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 2
  }
  

}

#ec2 vm
resource "aws_instance" "ec2_project" {
  ami           = "ami-0b6c6ebed2801a5cb"
  instance_type = "t2.micro"
  subnet_id      = aws_subnet.subnet_project_public.id
  vpc_security_group_ids = [aws_security_group.ec2_sg.id]
  tags = {
    Name = "ec2"
  }
  user_data = <<-EOF
    #!/bin/bash
    apt update -y
    apt install -y nginx
    systemctl enable nginx
    systemctl start nginx
  EOF
}

#ec2 security group
resource "aws_security_group" "ec2_sg" {
  name   = "ec2-sg"
  vpc_id = aws_vpc.vpc_project_public.id

  # ALB → EC2 (HTTP)
  ingress {
    from_port       = 80
    to_port         = 80
    protocol        = "tcp"
    security_groups = [aws_security_group.alb_sg.id]
  }

  # EC2 → qualquer lugar (updates, etc)
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}


#ebs

resource "aws_ebs_volume" "ebs_volume_project" {
  availability_zone = "us-east-1a"
  size              = 40

  tags = {
    Name = "ebs_project"
  }
}

#aws volume attachment

resource "aws_volume_attachment" "ebs_att" {
  device_name = "/dev/sdh"
  volume_id   = aws_ebs_volume.ebs_volume_project.id
  instance_id = aws_instance.ec2_project.id
}

#target group attachment

resource "aws_lb_target_group_attachment" "target_attachment_project" {
  target_group_arn = aws_lb_target_group.front_end.arn
  target_id        = aws_instance.ec2_project.id
  port             = 80
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.test.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.front_end.arn
  }
}
