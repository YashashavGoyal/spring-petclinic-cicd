# Spring PetClinic — End-to-End DevOps CI/CD Pipeline

An automated, end-to-end CI/CD pipeline for **Spring PetClinic** built with **GitHub Webhooks, Jenkins, Maven, SonarQube, Sonatype Nexus, Docker, and Ansible (AWS EC2 Dynamic Inventory)**.

## Architecture & Pipeline Flow

```text
GitHub Push (Webhook)
   │
   ▼
Jenkins Controller (EC2 #1) ──► Build & Deploy Agent (EC2 #3)
                                  ├─ 1. Checkout code from GitHub
                                  ├─ 2. Maven build & unit/H2 tests (mvn -B clean package)
                                  ├─ 3. SonarQube static analysis & Quality Gate check
                                  ├─ 4. Upload versioned .jar to Nexus (maven2 hosted)
                                  ├─ 5. Build non-root Docker image & push to Nexus Docker registry
                                  └─ 6. Run Ansible (aws_ec2 dynamic inventory)
                                           │
                                           ▼
                                  Target Server (EC2 #4)
                                    ├─ docker pull from Nexus (:8082)
                                    ├─ Replace running container (:8080)
                                    └─ Verify HTTP 200 health check
```

## Tech Stack

| Component | Purpose |
| :--- | :--- |
| **GitHub Webhook** | Triggers Jenkins automatically on `push` to `main` |
| **Jenkins** | Declarative Pipeline (`Jenkinsfile`) orchestrating all stages |
| **Maven** | Compiles Java 17 app, runs tests, and publishes JUnit reports |
| **SonarQube** | Code quality scanning + Quality Gate enforcement |
| **Sonatype Nexus** | Stores both `.jar` artifacts (`petclinic-maven`) and Docker images (`petclinic-docker`) |
| **Docker** | Lightweight `eclipse-temurin:17-jre-alpine` image running as a non-root user |
| **Ansible** | Deploys container to target servers discovered via `amazon.aws.aws_ec2` dynamic inventory |

## Repository Structure

```text
.
├── Jenkinsfile             # Declarative CI/CD pipeline
├── Dockerfile              # Non-root Alpine JRE 17 container image
├── .dockerignore           # Excludes source/git files from Docker build context
├── pom.xml                 # Maven build configuration
├── src/                    # Spring PetClinic Java source & tests
└── ansible/
    ├── ansible.cfg         # Privilege escalation & aws_ec2 plugin config
    ├── aws_ec2.yml         # AWS EC2 dynamic inventory (tag:Role=petclinic-target)
    └── playbook.yml        # Pulls image from Nexus, restarts container, checks HTTP 200
```

## Infrastructure Layout (4 AWS EC2s)

1. **EC2 #1 (`jenkins-sonar`):** Jenkins Controller + SonarQube Server (Docker, port `9000`)
2. **EC2 #2 (`nexus-server`):** Sonatype Nexus (Maven repo on `:8081`, Docker Hosted registry on `:8082`)
3. **EC2 #3 (`build-deploy-agent`):** Jenkins Agent running Maven, Docker, and Ansible (`AmazonEC2ReadOnlyAccess` IAM role)
4. **EC2 #4 (`target-server`):** Application host running the PetClinic Docker container on port `8080`
