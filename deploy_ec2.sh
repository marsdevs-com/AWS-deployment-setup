#!/bin/bash

# AWS EC2 Deployment Script
# This script creates an EC2 instance with user-specified parameters

set -e  # Exit on any error

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Function to print colored output
print_info() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

print_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

print_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $1"
}

# Function to check if AWS CLI is installed
check_aws_cli() {
    if ! command -v aws &> /dev/null; then
        print_error "AWS CLI is not installed. Please install it first."
        print_info "Visit: https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html"
        exit 1
    fi
}

# Function to check AWS credentials
check_aws_credentials() {
    print_info "Checking AWS credentials..."
    if ! aws sts get-caller-identity &> /dev/null; then
        print_error "AWS credentials not configured or invalid."
        print_info "Please run 'aws configure' to set up your credentials."
        exit 1
    fi
    print_success "AWS credentials are valid"
}

# Function to get user input with default values
get_user_input() {
    # Warning about AWS keys
    print_warning "Before using this script, you must have AWS keys set up!"

    # Get AWS region
    echo
    print_info "Available AWS regions (some examples):"
    echo "us-east-1, us-west-2, eu-west-1, ap-southeast-1, etc."
    read -p "Enter AWS region (default: us-east-1): " aws_region
    aws_region=${aws_region:-us-east-1}

    # Get EC2 instance type
    echo
    read -p "Enter EC2 instance type (default: t2.micro): " instance_type
    instance_type=${instance_type:-t2.micro}

    # Get storage size
    echo
    read -p "Enter storage size in GB (default: 30): " storage_size
    storage_size=${storage_size:-30}

    # Validate storage size
    if ! [[ "$storage_size" =~ ^[0-9]+$ ]] || [ "$storage_size" -lt 8 ]; then
        print_error "Storage size must be a number and at least 8GB"
        exit 1
    fi

    # Get instance name
    echo
    read -p "Enter instance name (default: Deployment-Instance): " instance_name
    instance_name=${instance_name:-Deployment-Instance}

    # Get ports to open
    echo
    print_info "Enter ports to open in security group (comma-separated, e.g., 22,80,443):"
    read -p "Ports (default: 22): " ports_input
    ports_input=${ports_input:-22}
    
    # Always include port 22 if not already specified
    if [[ "$ports_input" != *"22"* ]]; then
        ports_input="22,$ports_input"
    fi
    
    # Parse ports and validate
    IFS=',' read -ra PORTS <<< "$ports_input"
    for port in "${PORTS[@]}"; do
        port=$(echo "$port" | xargs) # trim whitespace
        if ! [[ "$port" =~ ^[0-9]+$ ]] || [ "$port" -lt 1 ] || [ "$port" -gt 65535 ]; then
            print_error "Invalid port: $port. Ports must be numbers between 1-65535"
            exit 1
        fi
    done
    
    print_info "Will open ports: ${PORTS[*]}"
}

# Function to get Ubuntu AMI ID for the specified region
get_ubuntu_ami() {
    print_info "Getting latest Ubuntu 22.04 LTS AMI for region: $aws_region"
    print_info "This may take a moment..."
    
    # Get the latest Ubuntu 22.04 LTS AMI ID
    ami_id=$(timeout 30 aws ec2 describe-images \
        --region "$aws_region" \
        --owners 099720109477 \
        --filters "Name=name,Values=ubuntu/images/hvm-ssd/ubuntu-jammy-22.04-amd64-server-*" \
        --query 'Images | sort_by(@, &CreationDate) | [-1].ImageId' \
        --output text 2>&1)
    
    if [[ $? -ne 0 ]]; then
        print_error "Failed to get AMI information:"
        echo "$ami_id" >&2
        exit 1
    fi
    
    if [[ -z "$ami_id" || "$ami_id" == "None" ]]; then
        print_error "Could not find Ubuntu AMI in region: $aws_region"
        exit 1
    fi
    
    print_success "Found Ubuntu AMI: $ami_id"
    echo "$ami_id"
}

# Function to create security group
create_security_group() {
    local sg_name="ec2-deployment-sg-$(date +%s)"
    print_info "Creating security group: $sg_name"
    
    # Create security group
    sg_id=$(aws ec2 create-security-group \
        --region "$aws_region" \
        --group-name "$sg_name" \
        --description "Security group for EC2 deployment script" \
        --output text --query 'GroupId' 2>&1)
    
    if [[ $? -ne 0 ]]; then
        print_error "Failed to create security group:"
        echo "$sg_id" >&2
        exit 1
    fi
    
    # Add port access rules
    for port in "${PORTS[@]}"; do
        port=$(echo "$port" | xargs) # trim whitespace
        print_info "Opening port $port..."
        aws ec2 authorize-security-group-ingress \
            --region "$aws_region" \
            --group-id "$sg_id" \
            --protocol tcp \
            --port "$port" \
            --cidr 0.0.0.0/0 &> /dev/null
    done
    
    print_success "Security group created: $sg_id"
    echo "$sg_id"
}

# Function to create EC2 instance
create_ec2_instance() {
    local ami_id="$1"
    local sg_id="$2"
    
    print_info "=== ENTERING create_ec2_instance FUNCTION ==="
    print_info "Creating EC2 instance..."
    print_info "Instance Type: $instance_type"
    print_info "Storage Size: ${storage_size}GB"
    print_info "Instance Name: $instance_name"
    print_info "AMI ID: $ami_id"
    print_info "Security Group ID: $sg_id"
    
    # Create the instance with block device mapping for custom storage size
    print_info "Launching EC2 instance with ${storage_size}GB root volume..."
    
    # Debug: Show the exact command being run
    print_info "Running: aws ec2 run-instances --region $aws_region --image-id $ami_id --instance-type $instance_type --security-group-ids $sg_id --block-device-mappings"
    
    # Try the command and capture both output and error
    print_info "Executing AWS CLI command..."
    aws_output=$(timeout 60 aws ec2 run-instances \
        --region "$aws_region" \
        --image-id "$ami_id" \
        --instance-type "$instance_type" \
        --security-group-ids "$sg_id" \
        --block-device-mappings "[{\"DeviceName\":\"/dev/sda1\",\"Ebs\":{\"VolumeSize\":${storage_size},\"VolumeType\":\"gp3\"}}]" \
        --output text \
        --query 'Instances[0].InstanceId' 2>&1)
    
    if [[ $? -ne 0 ]]; then
        print_error "AWS CLI command failed:"
        echo "$aws_output"
        exit 1
    fi
    
    instance_id="$aws_output"
    
    if [[ -z "$instance_id" || "$instance_id" == "None" ]]; then
        print_error "Failed to create EC2 instance"
        print_error "AWS output: $aws_output"
        exit 1
    fi
    
    # Add tags after instance creation
    aws ec2 create-tags \
        --region "$aws_region" \
        --resources "$instance_id" \
        --tags "Key=Name,Value=$instance_name" &> /dev/null
    
    print_success "EC2 instance created: $instance_id"
    echo "$instance_id"
}

# Function to get instance details
get_instance_details() {
    local instance_id="$1"
    
    print_info "Waiting for instance to be running..."
    aws ec2 wait instance-running --region "$aws_region" --instance-ids "$instance_id"
    
    # Get public IP
    public_ip=$(aws ec2 describe-instances \
        --region "$aws_region" \
        --instance-ids "$instance_id" \
        --query 'Reservations[0].Instances[0].PublicIpAddress' \
        --output text)
    
    print_success "Instance is now running!"
    echo
    print_info "Instance Details:"
    echo "Instance ID: $instance_id"
    echo "Public IP: $public_ip"
    echo "Instance Type: $instance_type"
    echo "Storage Size: ${storage_size}GB"
    echo "Region: $aws_region"
    echo
    print_info "You can connect to your instance using:"
    echo "ssh -i your-key.pem ubuntu@$public_ip"
}

# Main execution
main() {
    echo "=========================================="
    echo "    AWS EC2 Deployment Script"
    echo "=========================================="
    echo
    
    # Check prerequisites
    check_aws_cli
    check_aws_credentials
    
    # Get user input
    print_info "Getting user input..."
    get_user_input
    
    # Get Ubuntu AMI
    print_info "Step 1: Getting Ubuntu AMI..."
    print_info "Getting latest Ubuntu 22.04 LTS AMI for region: $aws_region"
    ami_id=$(aws ec2 describe-images \
        --region "$aws_region" \
        --owners 099720109477 \
        --filters "Name=name,Values=ubuntu/images/hvm-ssd/ubuntu-jammy-22.04-amd64-server-*" \
        --query 'Images | sort_by(@, &CreationDate) | [-1].ImageId' \
        --output text)
    
    if [[ -z "$ami_id" || "$ami_id" == "None" ]]; then
        print_error "Could not find Ubuntu AMI in region: $aws_region"
        exit 1
    fi
    print_success "Found Ubuntu AMI: $ami_id"
    
    # Create security group
    print_info "Step 2: Creating security group..."
    sg_name="ec2-deployment-sg-$(date +%s)"
    print_info "Creating security group: $sg_name"
    sg_id=$(aws ec2 create-security-group \
        --region "$aws_region" \
        --group-name "$sg_name" \
        --description "Security group for EC2 deployment script" \
        --output text --query 'GroupId')
    
    # Add port access rules
    for port in "${PORTS[@]}"; do
        port=$(echo "$port" | xargs) # trim whitespace
        print_info "Opening port $port..."
        aws ec2 authorize-security-group-ingress \
            --region "$aws_region" \
            --group-id "$sg_id" \
            --protocol tcp \
            --port "$port" \
            --cidr 0.0.0.0/0 &> /dev/null
    done
    print_success "Security group created: $sg_id"
    
    # Create EC2 instance
    print_info "Step 3: Creating EC2 instance..."
    print_info "Instance Type: $instance_type"
    print_info "Storage Size: ${storage_size}GB"
    print_info "Instance Name: $instance_name"
    
    instance_id=$(aws ec2 run-instances \
        --region "$aws_region" \
        --image-id "$ami_id" \
        --instance-type "$instance_type" \
        --security-group-ids "$sg_id" \
        --block-device-mappings "[{\"DeviceName\":\"/dev/sda1\",\"Ebs\":{\"VolumeSize\":${storage_size},\"VolumeType\":\"gp3\"}}]" \
        --output text --query 'Instances[0].InstanceId')
    
    if [[ -z "$instance_id" || "$instance_id" == "None" ]]; then
        print_error "Failed to create EC2 instance"
        exit 1
    fi
    
    # Add tags
    aws ec2 create-tags \
        --region "$aws_region" \
        --resources "$instance_id" \
        --tags "Key=Name,Value=$instance_name" &> /dev/null
    
    print_success "EC2 instance created: $instance_id"
    
    # Get and display instance details
    print_info "Step 4: Getting instance details..."
    print_info "Waiting for instance to be running..."
    aws ec2 wait instance-running --region "$aws_region" --instance-ids "$instance_id"
    
    # Get public IP
    public_ip=$(aws ec2 describe-instances \
        --region "$aws_region" \
        --instance-ids "$instance_id" \
        --query 'Reservations[0].Instances[0].PublicIpAddress' \
        --output text)
    
    print_success "Instance is now running!"
    echo
    print_info "Instance Details:"
    echo "Instance ID: $instance_id"
    echo "Public IP: $public_ip"
    echo "Instance Type: $instance_type"
    echo "Storage Size: ${storage_size}GB"
    echo "Region: $aws_region"
    echo "Instance Name: $instance_name"
    echo "Open Ports: ${PORTS[*]}"
    echo
    print_info "This script doesnt use any pem key while creating the instance, so you can connect to your instance using concole"
    
    print_success "Deployment completed successfully!"
}

# Run main function
main "$@"
