terraform {
  required_providers {
    http = {
      source  = "hashicorp/http"
      version = "~> 3.0"
    }
  }
}


provider "aws" {
  region = "eu-central-1"
}

# Use default VPC
data "aws_vpc" "default" {
  default = true
}

data "http" "my_ip" {
  url = "https://api.ipify.org"
}

resource "aws_security_group" "web_sg" {
    name = "node-app-sg"
    vpc_id = data.aws_vpc.default.id


    ingress {
        description = "Allow HTTP from Anywhere"
        from_port = 80
        to_port = 80
        protocol = "tcp"
        cidr_blocks = ["0.0.0.0/0"]
    }

    ingress {
        description = "SSH from my IP"
        from_port   = 22
        to_port     = 22
        protocol    = "tcp"
        cidr_blocks = ["${trimspace(data.http.my_ip.response_body)}/32"]
    }

    egress {
        from_port = 0
        to_port = 0
        protocol = -1
        cidr_blocks = ["0.0.0.0/0"]
    }

    tags = {
        Name = "node-nginx-sg"
    }
  
}


resource "aws_instance" "node_app_deployment" {
  ami = "ami-096a4fdbcf530d8e0"
  instance_type = "t3.micro"
  key_name = "WebServerKeyPair"
  vpc_security_group_ids = [ aws_security_group.web_sg.id ]

  user_data = <<-EOF
              #!/bin/bash
              set -e

              # Update system
              dnf update -y

              # Install Node.js (LTS via NodeSource) and nginx
              dnf install -y nginx
              curl -fsSL https://rpm.nodesource.com/setup_lts.x | bash -
              dnf install -y nodejs

              # Create app
              mkdir -p /home/ec2-user/app 
              cd /home/ec2-user/app

              # Create app.js
              cat <<EOT > app.js
              const express = require('express');

              const app = express();
              const port = 3010;
        
              app.get('/', (req, res) => {
                res.send('Hello, World!');
              });

              app.get('/health', (req, res) => { 
                res.status(200).send('OK'); 
                });

              app.listen(port, () => {
                console.log('Server running on port 3010');
              });
              EOT

              
              npm init -y
              npm install express

              chown -R ec2-user:ec2-user /home/ec2-user/app

              # Run app on port 80
          
              # SYSTEMD SERVICE SETUP
              cat <<EOT > /etc/systemd/system/nodeapp.service
              [Unit]
              Description=Node.js App
              After=network.target

              [Service]
              Type=simple
              User=ec2-user
              WorkingDirectory=/home/ec2-user/app
              ExecStart=/usr/bin/node /home/ec2-user/app/app.js
              Restart=always
              Environment=NODE_ENV=production

              [Install]
              WantedBy=multi-user.target
              EOT

              cat <<'EOT' > /etc/nginx/conf.d/nodeapp.conf
              server {
                  listen 80;

                  location / {
                      proxy_pass http://127.0.0.1:3010;
                      proxy_http_version 1.1;
                      proxy_set_header Upgrade $http_upgrade;
                      proxy_set_header Connection 'upgrade';
                      proxy_set_header Host $host;
                      proxy_cache_bypass $http_upgrade;
                  }
              }
              EOT

              # Enable and start service

              
              systemctl enable nginx
              systemctl start nginx
              systemctl daemon-reload
              systemctl enable --now nodeapp
              

              EOF

  tags = {
    Name = "node-http-app-last-fixed"
  }

}