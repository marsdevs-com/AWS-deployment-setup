#!/bin/bash

# Docker Setup and Repository Deployment Script
# This script installs Docker, clones a repository, and sets up environment files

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

# Function to check if running as root or with sudo
check_privileges() {
    if [[ $EUID -eq 0 ]]; then
        print_warning "Running as root. This is not recommended for Docker installation."
        print_info "Consider running as a regular user with sudo privileges."
    fi
}

# Function to update apt packages
update_apt() {
    print_info "Updating apt packages..."
    sudo apt update
    print_success "apt packages updated successfully"
}

# Function to check if Docker is already installed
check_docker_installed() {
    if command -v docker &> /dev/null && docker --version &> /dev/null; then
        print_success "Docker is already installed: $(docker --version)"
        return 0
    else
        return 1
    fi
}

# Function to check if docker-compose is already installed
check_docker_compose_installed() {
    if command -v docker-compose &> /dev/null && docker-compose --version &> /dev/null; then
        print_success "docker-compose is already installed: $(docker-compose --version)"
        return 0
    else
        return 1
    fi
}

# Function to install Docker
install_docker() {
    print_info "Installing Docker..."
    
    # Remove old Docker versions if they exist
    sudo apt remove -y docker docker-engine docker.io containerd runc 2>/dev/null || true
    
    # Install prerequisites
    sudo apt install -y \
        ca-certificates \
        curl \
        gnupg \
        lsb-release
    
    # Add Docker's official GPG key
    sudo mkdir -p /etc/apt/keyrings
    curl -fsSL https://download.docker.com/linux/ubuntu/gpg | sudo gpg --dearmor -o /etc/apt/keyrings/docker.gpg
    
    # Set up the repository
    echo \
        "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu \
        $(lsb_release -cs) stable" | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null
    
    # Update apt again
    sudo apt update
    
    # Install Docker Engine
    sudo apt install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
    
    print_success "Docker installed successfully"
}

# Function to install docker-compose (standalone)
install_docker_compose() {
    print_info "Installing docker-compose (standalone)..."
    
    # Get the latest version
    DOCKER_COMPOSE_VERSION=$(curl -s https://api.github.com/repos/docker/compose/releases/latest | grep 'tag_name' | cut -d\" -f4)
    
    # Download and install docker-compose
    sudo curl -L "https://github.com/docker/compose/releases/download/${DOCKER_COMPOSE_VERSION}/docker-compose-$(uname -s)-$(uname -m)" -o /usr/local/bin/docker-compose
    
    # Make it executable
    sudo chmod +x /usr/local/bin/docker-compose
    
    # Create symlink for easier access
    sudo ln -sf /usr/local/bin/docker-compose /usr/bin/docker-compose
    
    print_success "docker-compose installed successfully"
}

# Function to configure Docker for current user
configure_docker_user() {
    print_info "Configuring Docker for current user..."
    
    # Add user to docker group
    sudo usermod -aG docker $USER
    
    print_success "User added to docker group"
    print_warning "You may need to log out and log back in for group changes to take effect"
    print_info "Alternatively, you can run 'newgrp docker' to apply group changes immediately"
}

# Function to get repository URL from user
get_repo_url() {
    echo
    print_info "Repository Configuration"
    echo "=========================="
    echo
    print_info "Please provide the repository URL with embedded GitHub PAT and username."
    print_info "Format: https://username:token@github.com/owner/repo.git"
    echo
    read -p "Enter repository URL: " repo_url
    
    if [[ -z "$repo_url" ]]; then
        print_error "Repository URL cannot be empty"
        exit 1
    fi
    
    # Basic validation for GitHub URL
    if [[ ! "$repo_url" =~ ^https://.*@github\.com/.*\.git$ ]]; then
        print_warning "URL format doesn't match expected pattern: https://username:token@github.com/owner/repo.git"
        print_info "Continuing anyway..."
    fi
    
    print_success "Repository URL set: $repo_url"
}

# Function to get branch name from user
get_branch_name() {
    echo
    print_info "Branch Configuration"
    echo "====================="
    echo
    read -p "Enter branch name to clone (default: main): " branch_name
    branch_name=${branch_name:-main}
    
    print_success "Branch set: $branch_name"
}

# Function to get Docker command from user
get_docker_command() {
    echo
    print_info "Docker Command Configuration"
    echo "==============================="
    echo
    print_info "What Docker command do you want to use to run your application?"
    print_info "Common options:"
    echo "1. docker-compose up -d (for docker-compose.yml files)"
    echo "2. docker-compose up (for docker-compose.yml files, with logs)"
    echo "3. docker run [options] (for single container)"
    echo "4. Custom command"
    echo
    read -p "Enter your choice (1-4) or custom command: " docker_choice
    
    case "$docker_choice" in
        1)
            docker_command="sudo docker-compose up -d"
            ;;
        2)
            docker_command="sudo docker-compose up"
            ;;
        3)
            read -p "Enter your docker run command: " docker_command
            # Add sudo if not already present
            if [[ ! "$docker_command" =~ ^sudo ]]; then
                docker_command="sudo $docker_command"
            fi
            ;;
        4)
            read -p "Enter your custom Docker command: " docker_command
            # Add sudo if not already present
            if [[ ! "$docker_command" =~ ^sudo ]]; then
                docker_command="sudo $docker_command"
            fi
            ;;
        *)
            docker_command="$docker_choice"
            # Add sudo if not already present
            if [[ ! "$docker_command" =~ ^sudo ]]; then
                docker_command="sudo $docker_command"
            fi
            ;;
    esac
    
    print_success "Docker command set: $docker_command"
}

# Function to get clone directory from user
get_clone_directory() {
    echo
    print_info "Clone Directory Configuration"
    echo "==============================="
    echo
    read -p "Enter folder path where to clone the repo (default: /home/$USER/projects): " clone_path
    clone_path=${clone_path:-/home/$USER/projects}
    
    # Create directory if it doesn't exist
    if [[ ! -d "$clone_path" ]]; then
        print_info "Creating directory: $clone_path"
        mkdir -p "$clone_path"
    fi
    
    print_success "Clone directory set: $clone_path"
}

# Function to get .env file content from user
get_env_content() {
    echo
    print_info "Environment File Configuration"
    echo "==============================="
    echo
    read -p "Do you want to provide a .env file? (y/N): " provide_env
    
    if [[ ! "$provide_env" =~ ^[Yy]$ ]]; then
        print_info "Skipping .env file creation"
        return 1
    fi
    
    echo
    print_info "Please paste your .env file content below."
    print_info "After pasting, type 'DONE' on a new line and press Enter to finish."
    echo
    print_warning "If you don't have a .env file, just type 'DONE' and press Enter to skip."
    echo
    
    # Create a temporary file to store the content
    temp_env_file=$(mktemp)
    
    print_info "Paste your .env content now (type 'DONE' when finished):"
    echo "------------------------------------------------------------"
    
    # Use a simple method to capture input
    while IFS= read -r line; do
        if [[ "$line" == "DONE" ]]; then
            break
        fi
        echo "$line" >> "$temp_env_file"
    done
    
    # Check if file has content
    if [[ ! -s "$temp_env_file" ]]; then
        print_warning "No .env content provided - skipping .env file creation"
        rm -f "$temp_env_file"
        return 1
    fi
    
    print_success ".env content captured"
    # Store the temp file path in a global variable
    TEMP_ENV_FILE="$temp_env_file"
}

# Function to ask for .env file path
get_env_file_path() {
    # Set default .env path to the repository folder
    default_env_path="$repo_folder/.env"
    echo
    read -p "Enter path for .env file (default: $default_env_path): " env_file_path
    env_file_path=${env_file_path:-$default_env_path}
    
    # If the path is a directory, append .env to it
    if [[ -d "$env_file_path" ]]; then
        env_file_path="$env_file_path/.env"
        print_info "Path is a directory, appending .env: $env_file_path"
    fi
    
    print_success ".env file path set: $env_file_path"
}

# Function to clone repository
clone_repository() {
    print_info "Cloning repository..."
    
    # Extract repository name from URL for folder name
    repo_name=$(basename "$repo_url" .git)
    repo_folder="$clone_path/$repo_name"
    
    # Clone the repository
    if [[ -d "$repo_folder" ]]; then
        print_warning "Directory $repo_folder already exists"
        read -p "Do you want to remove it and clone fresh? (y/N): " remove_existing
        if [[ "$remove_existing" =~ ^[Yy]$ ]]; then
            rm -rf "$repo_folder"
        else
            print_info "Skipping clone due to existing directory"
            return
        fi
    fi
    
    git clone -b "$branch_name" "$repo_url" "$repo_folder"
    
    if [[ $? -eq 0 ]]; then
        print_success "Repository cloned successfully to: $repo_folder"
        
        # Fix ownership to current user
        print_info "Fixing directory ownership..."
        sudo chown -R $USER:$USER "$repo_folder"
        print_success "Directory ownership fixed"
    else
        print_error "Failed to clone repository"
        exit 1
    fi
}

# Function to create .env file
create_env_file() {
    print_info "Creating .env file..."
    
    # Ensure the directory exists
    env_dir=$(dirname "$env_file_path")
    if [[ ! -d "$env_dir" ]]; then
        print_info "Creating directory: $env_dir"
        mkdir -p "$env_dir"
    fi
    
    # Copy content from temporary file to final location
    cp "$TEMP_ENV_FILE" "$env_file_path"
    
    # Set appropriate permissions
    chmod 600 "$env_file_path"
    
    # Ensure proper ownership
    chown $USER:$USER "$env_file_path"
    
    # Clean up temporary file
    rm -f "$TEMP_ENV_FILE"
    
    print_success ".env file created at: $env_file_path"
}

# Function to run the Docker application
run_docker_application() {
    print_info "Running Docker application..."
    
    # Navigate to the repository folder
    cd "$repo_folder"
    
    print_info "Current directory: $(pwd)"
    print_info "Executing: $docker_command"
    
    # Execute the Docker command
    if eval "$docker_command"; then
        print_success "Docker application started successfully!"
    else
        print_error "Failed to start Docker application"
        print_info "You can try running the command manually: $docker_command"
        return 1
    fi
}

# Function to verify Docker installation
verify_docker() {
    print_info "Verifying Docker installation..."
    
    # Check if Docker is running
    if sudo systemctl is-active --quiet docker; then
        print_success "Docker service is running"
    else
        print_info "Starting Docker service..."
        sudo systemctl start docker
        sudo systemctl enable docker
        print_success "Docker service started and enabled"
    fi
    
    # Test Docker
    if sudo docker --version &> /dev/null; then
        print_success "Docker is working correctly"
    else
        print_error "Docker verification failed"
        exit 1
    fi
    
    # Test docker-compose
    if docker-compose --version &> /dev/null; then
        print_success "docker-compose is working correctly"
    else
        print_error "docker-compose verification failed"
        exit 1
    fi
}

# Function to display final information
display_final_info() {
    echo
    print_success "Setup completed successfully!"
    echo
    print_info "Summary:"
    echo "========="
    echo "Repository URL: $repo_url"
    echo "Branch: $branch_name"
    echo "Clone Directory: $clone_path"
    echo "Repository Folder: $repo_folder"
    echo "Docker Command: $docker_command"
    if [[ -n "$env_file_path" ]]; then
        echo ".env File: $env_file_path"
    else
        echo ".env File: Not created (skipped)"
    fi
    echo
    print_info "Next steps:"
    echo "1. Navigate to your project: cd $repo_folder"
    if [[ -n "$env_file_path" ]]; then
        echo "2. Check your .env file: cat $env_file_path"
        echo "3. Your application should already be running!"
        echo "4. To stop the application: sudo docker-compose down"
        echo "5. To restart: $docker_command"
    else
        echo "2. Create your .env file if needed"
        echo "3. Your application should already be running!"
        echo "4. To stop the application: sudo docker-compose down"
        echo "5. To restart: $docker_command"
    fi
    echo
    print_warning "Note: You may need to run 'newgrp docker' or log out/in for Docker group changes to take effect"
}

# Main execution
main() {
    echo "=========================================="
    echo "    Docker Setup and Repository Script"
    echo "=========================================="
    echo
    
    # Check privileges
    check_privileges
    
    # Step 1: Update apt
    print_info "Step 1: Updating apt packages..."
    update_apt
    
    # Step 2: Install Docker (if not already installed)
    print_info "Step 2: Checking Docker installation..."
    if ! check_docker_installed; then
        print_info "Docker not found, installing..."
        install_docker
    else
        print_info "Docker already installed, skipping installation"
    fi
    
    # Step 3: Install docker-compose (if not already installed)
    print_info "Step 3: Checking docker-compose installation..."
    if ! check_docker_compose_installed; then
        print_info "docker-compose not found, installing..."
        install_docker_compose
    else
        print_info "docker-compose already installed, skipping installation"
    fi
    
    # Step 4: Configure Docker user
    print_info "Step 4: Configuring Docker user..."
    configure_docker_user
    
    # Step 5: Get repository URL
    get_repo_url
    
    # Step 6: Get branch name
    get_branch_name
    
    # Step 7: Get Docker command
    get_docker_command
    
    # Step 8: Get clone directory
    get_clone_directory
    
    # Step 9: Get .env content
    print_info "Step 9: Getting .env content..."
    get_env_content
    env_file_provided=$?
    
    # Step 10: Get .env file path (only if .env content was provided)
    if [[ $env_file_provided -eq 0 ]]; then
        get_env_file_path
    else
        print_info "Skipping .env file creation"
        env_file_path=""
    fi
    
    # Step 11: Clone repository
    print_info "Step 11: Cloning repository..."
    clone_repository
    
    # Step 12: Create .env file (only if .env content was provided)
    if [[ $env_file_provided -eq 0 ]]; then
        print_info "Step 12: Creating .env file..."
        create_env_file
    fi
    
    # Step 13: Verify Docker installation
    print_info "Step 13: Verifying Docker installation..."
    verify_docker
    
    # Step 14: Run Docker application
    print_info "Step 14: Starting Docker application..."
    run_docker_application
    
    # Step 15: Display final information
    display_final_info
}

# Run main function
main "$@"
