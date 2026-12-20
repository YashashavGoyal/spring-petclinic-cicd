# Infrastructure & Tools Setup Guide

This guide documents the complete AWS EC2 infrastructure and tool configuration required to recreate the **Spring PetClinic CI/CD Pipeline** from scratch.

---

## 1. AWS EC2 Architecture (4 Instances — `us-east-2`)

| # | Hostname | Instance Type | vCPU / RAM / Disk | Swap | Roles |
| :-: | :--- | :--- | :--- | :-: | :--- |
| 1 | `jenkins-sonar` | `c7i-flex.large` | 2 vCPU / 4 GB / 30 GB | 3 GB | Jenkins Controller + SonarQube Server |
| 2 | `nexus-server` | `c7i-flex.large` | 2 vCPU / 4 GB / 12 GB | — | Sonatype Nexus (`maven2` + `docker` hosted) |
| 3 | `build-deploy-agent` | `t3.small` | 2 vCPU / 2 GB / 12 GB | 2 GB | Jenkins Agent (`maven`, `docker`, `ansible`) |
| 4 | `target-server` | `t3.micro` | 2 vCPU / 1 GB / 10 GB | 1.5 GB | Docker Runtime (Spring PetClinic app) |

![AWS EC2 Instances and Target Tag](../img/01-aws-ec2-instances-and-target-tag.png)

### Required EC2 Tag (Target Server)
Tag **EC2 #4 (`target-server`)** so Ansible's `aws_ec2` dynamic inventory can discover it automatically:
- **Key:** `Role`
- **Value:** `petclinic-target`

### AWS Security Group Ports
- **EC2 #1 (`jenkins-sonar`):** `8080` (Jenkins UI + GitHub Webhook), `9000` (SonarQube UI + Scanner)
- **EC2 #2 (`nexus-server`):** `8081` (Nexus UI + Maven repo), `8082` (Nexus Docker Hosted registry)
- **EC2 #3 (`build-deploy-agent`):** `22` (SSH from Jenkins Controller)
- **EC2 #4 (`target-server`):** `22` (SSH from Build & Deploy Agent), `8080` (PetClinic HTTP)

---

## 2. Swap & Hostnames (EC2 #1, #3, #4)

Add swap files on the root EBS volume so JVM builds and containers never hit Out-of-Memory errors:

```bash
# Run on EC2 #1 (3G), EC2 #3 (2G), and EC2 #4 (1536M)
sudo fallocate -l 2G /swapfile
sudo chmod 600 /swapfile
sudo mkswap /swapfile
sudo swapon /swapfile
echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab
free -h
```

Set descriptive hostnames on each machine:
```bash
sudo hostnamectl set-hostname jenkins-sonar       # EC2 #1
sudo hostnamectl set-hostname nexus-server        # EC2 #2
sudo hostnamectl set-hostname build-deploy-agent  # EC2 #3
sudo hostnamectl set-hostname target-server       # EC2 #4
```

---

## 3. EC2 #1 (`jenkins-sonar`) — SonarQube Setup

Jenkins Controller runs on port `8080`. SonarQube runs alongside it in Docker on port `9000` with tuned JVM memory limits.

1. Set `vm.max_map_count` persistently (required by SonarQube's embedded Elasticsearch):
   ```bash
   echo "vm.max_map_count=524288" | sudo tee -a /etc/sysctl.conf
   sudo sysctl -p
   ```

2. Install Docker and launch `sonarqube:community`:
   ```bash
   sudo apt update && sudo apt install -y docker.io
   sudo usermod -aG docker $USER

   docker run -d --name sonarqube --restart unless-stopped \
     -p 9000:9000 \
     -e SONAR_ES_JAVA_OPTS="-Xms256m -Xmx512m" \
     -e SONAR_WEB_JAVAOPTS="-Xms256m -Xmx512m" \
     -e SONAR_CE_JAVAOPTS="-Xms256m -Xmx512m" \
     -v sonarqube_data:/opt/sonarqube/data \
     -v sonarqube_extensions:/opt/sonarqube/extensions \
     -v sonarqube_logs:/opt/sonarqube/logs \
     sonarqube:community
   ```

3. Log in at `http://<EC2-1-PUBLIC-IP>:9000` (`admin` / `admin`) and:
   - **Generate a Global Analysis Token** (*My Account $\rightarrow$ Security $\rightarrow$ Generate Tokens*).
   ![SonarQube Analysis Token](../img/07-sonarqube-analysis-token.png)
   - **Allow Private VPC Subnet for Webhooks** (*Administration $\rightarrow$ Configuration $\rightarrow$ General Settings $\rightarrow$ Security $\rightarrow$ Webhooks $\rightarrow$ Allowed addresses*): add `172.31.0.0/16` (your AWS VPC CIDR) so SonarQube can send webhooks to Jenkins over private IP.
   ![SonarQube Webhook Allowed VPC](../img/21-sonarqube-webhook-allowed-vpc.png)
   - **Create Jenkins Webhook** (*Administration $\rightarrow$ Configuration $\rightarrow$ Webhooks $\rightarrow$ Create*):
     - URL: `http://<EC2-1-PUBLIC-IP>:8080/sonarqube-webhook/`
   ![SonarQube Jenkins Webhook](../img/08-sonarqube-jenkins-webhook.png)

---

## 4. EC2 #2 (`nexus-server`) — Sonatype Nexus Setup

1. Run Sonatype Nexus with **both** `8081` (UI / Maven) and `8082` (Docker registry) exposed:
   ```bash
   docker run -d --name nexus --restart unless-stopped \
     -p 8081:8081 -p 8082:8082 \
     -v nexus-data:/nexus-data \
     sonatype/nexus3
   ```

2. In the Nexus UI (`http://<EC2-2-PUBLIC-IP>:8081`):
   - **Create Maven Repository:** `maven2 (hosted)` $\rightarrow$ Name: `petclinic-maven` $\rightarrow$ Version policy: `Mixed` $\rightarrow$ Deployment policy: `Allow redeploy`.
   - **Create Docker Repository:** `docker (hosted)` $\rightarrow$ Name: `petclinic-docker` $\rightarrow$ HTTP connector port: `8082` $\rightarrow$ Deployment policy: **`Allow redeploy`** *(required so `:latest` can be updated on every build)*.
   - **Enable Docker Bearer Token Realm:** *Settings $\rightarrow$ Security $\rightarrow$ Realms* $\rightarrow$ move **`Docker Bearer Token Realm`** to **Active** and **Save**.
   ![Nexus Docker Bearer Realm](../img/06-nexus-docker-bearer-realm.png)

---

## 5. EC2 #3 (`build-deploy-agent`) — Maven, Docker, Ansible & IAM

1. Install **OpenJDK 21 JDK**, **Maven**, **Docker**, and **AWS Python dependencies**:
   ```bash
   sudo apt update && sudo apt install -y openjdk-21-jdk maven docker.io python3-boto3 python3-botocore
   sudo usermod -aG docker ubuntu
   ansible-galaxy collection install amazon.aws
   ```

2. Allow Docker to push to Nexus over HTTP (`<NEXUS_PRIVATE_IP>:8082`):
   ```bash
   echo '{"insecure-registries": ["172.31.46.126:8082"]}' | sudo tee /etc/docker/daemon.json
   sudo systemctl restart docker
   ```

3. **Create & Attach IAM Role for Dynamic Inventory:**
   - Create an EC2 IAM Role (`ansible-ec2-dynamic-inventory-role`) with **`AmazonEC2ReadOnlyAccess`**.
   ![AWS IAM Role for Dynamic Inventory](../img/02-aws-iam-role-ec2-readonly.png)
   - Attach it to **EC2 #3 (`build-deploy-agent`)** via *Actions $\rightarrow$ Security $\rightarrow$ Modify IAM role*.
   ![IAM Role Attached to Agent](../img/03-aws-iam-role-attached-to-agent.png)

---

## 6. EC2 #4 (`target-server`) — Docker Runtime

1. Install Docker and configure the Nexus insecure registry:
   ```bash
   sudo apt update && sudo apt install -y docker.io
   sudo usermod -aG docker ubuntu
   echo '{"insecure-registries": ["172.31.46.126:8082"]}' | sudo tee /etc/docker/daemon.json
   sudo systemctl restart docker
   ```

---

## 7. Jenkins Controller Configuration

1. **Plugins:** Install **SonarQube Scanner for Jenkins** (*Manage Jenkins $\rightarrow$ Plugins*).
2. **Agent Node (`agent-linux`):**
   - Connect EC2 #3 via SSH using `ansible-agent-ssh` and verify it is **Online**.
   ![Jenkins Nodes Online](../img/04-jenkins-nodes-online.png)
   - Set node **Labels** to `maven docker ansible`.
   ![Jenkins Agent Labels](../img/05-jenkins-agent-labels.png)
3. **Credentials (*Manage Jenkins $\rightarrow$ Credentials $\rightarrow$ Global*):**
   - `sonarqube-token` (*Secret text*) — SonarQube analysis token
   - `nexus-creds` (*Username with password*) — Nexus login
   - `ansible-agent-ssh` (*SSH Username with private key*) — `ubuntu` SSH key
   ![Jenkins Credentials](../img/10-jenkins-credentials.png)
4. **System Config (*Manage Jenkins $\rightarrow$ System*):**
   - **SonarQube servers:** Name = `sonarqube`, URL = `http://<EC2-1-PRIVATE-IP>:9000`, Token = `sonarqube-token`.
   ![Add SonarQube Server in Jenkins](../img/09-jenkins-sonarqube-server.png)
   - **Global properties $\rightarrow$ Environment variables:**
     - `NEXUS_URL` = `http://<EC2-2-PRIVATE-IP>:8081`
     - `NEXUS_DOCKER_REGISTRY` = `<EC2-2-PRIVATE-IP>:8082`
   ![Jenkins Global Environment Variables](../img/11-jenkins-global-env-vars.png)
