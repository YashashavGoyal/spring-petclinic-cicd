# Spring PetClinic - End-to-End CI/CD Pipeline

![Java](https://img.shields.io/badge/Java_17-ED8B00?style=for-the-badge&logo=openjdk&logoColor=white)
![Spring Boot](https://img.shields.io/badge/Spring_Boot-6DB33F?style=for-the-badge&logo=springboot&logoColor=white)
![Jenkins](https://img.shields.io/badge/Jenkins-D24939?style=for-the-badge&logo=jenkins&logoColor=white)
![Maven](https://img.shields.io/badge/Apache_Maven-C71A36?style=for-the-badge&logo=apachemaven&logoColor=white)
![SonarQube](https://img.shields.io/badge/SonarQube-4E9BCD?style=for-the-badge&logo=sonarqube&logoColor=white)
![Nexus](https://img.shields.io/badge/Sonatype_Nexus-1B1F23?style=for-the-badge&logo=sonatype&logoColor=white)
![Docker](https://img.shields.io/badge/Docker-2496ED?style=for-the-badge&logo=docker&logoColor=white)
![Ansible](https://img.shields.io/badge/Ansible-EE0000?style=for-the-badge&logo=ansible&logoColor=white)
![AWS](https://img.shields.io/badge/AWS_EC2-FF9900?style=for-the-badge&logo=amazon-aws&logoColor=white)

An automated, end-to-end **DevOps CI/CD pipeline** for **Spring PetClinic** built on **AWS EC2**, integrating **GitHub Webhooks, Jenkins, Maven, SonarQube, Sonatype Nexus, Docker, and Ansible (AWS Dynamic Inventory)**.

> **Note:** This repository is forked from [spring-projects/spring-petclinic](https://github.com/spring-projects/spring-petclinic) to automate its build, code quality checks, artifact/container publishing, and deployment with Jenkins CI/CD.

**Repository**: [YashashavGoyal/spring-petclinic-cicd](https://github.com/YashashavGoyal/spring-petclinic-cicd)

---

## 🏗️ System Architecture

The entire CI/CD infrastructure runs across **4 AWS EC2 instances** (`us-east-2`) communicating over private VPC IPs:

1. **EC2 #1 (`jenkins-sonar` — `c7i-flex.large`)**: Hosts the **Jenkins Controller** (`:8080`) and **SonarQube Server** (`:9000` in Docker).
2. **EC2 #2 (`nexus-server` — `c7i-flex.large`)**: Hosts **Sonatype Nexus** with both a `maven2` hosted repository (`:8081`) for `.jar` artifacts and a `docker` hosted registry (`:8082`) for container images.
3. **EC2 #3 (`build-deploy-agent` — `t3.small`)**: Dedicated **Jenkins Agent** (`maven`, `docker`, `ansible`) with an attached **`AmazonEC2ReadOnlyAccess` IAM Role** for dynamic EC2 discovery.
4. **EC2 #4 (`target-server` — `t3.micro`)**: Runs the **Spring PetClinic** Docker container (`:8080`) as a non-root user (`appuser`) with JVM heap capped (`-Xmx350m`).

```mermaid
flowchart LR
    GH["GitHub Push (Webhook)"] --> JC["Jenkins Controller (EC2 #1)"]
    JC --> AG["Build & Deploy Agent (EC2 #3)"]

    subgraph CI["CI & Artifact Pipeline (EC2 #3)"]
        direction TB
        S1["1. Checkout Code"] --> S2["2. Maven Build & 80 Tests"]
        S2 --> S3["3. SonarQube Scan"]
        S3 --> S4["4. Quality Gate Check"]
        S4 --> S5["5. Upload .jar to Nexus"]
        S5 --> S6["6. Docker Build & Push"]
        S6 --> S7["7. Ansible Dynamic Deploy"]
    end

    AG --> S1
    S3 -. "Report" .-> SQ["SonarQube Server (EC2 #1:9000)"]
    SQ -. "Webhook" .-> S4
    S5 --> NX1["Nexus Maven2 (:8081)"]
    S6 --> NX2["Nexus Docker (:8082)"]
    S7 -- "aws_ec2 Inventory" --> TG["Target Server (EC2 #4:8080)"]
    NX2 -- "docker pull" --> TG
```

### AWS EC2 & IAM Setup
Running EC2 instances with the `Role=petclinic-target` tag on the Target Server and `AmazonEC2ReadOnlyAccess` attached to the Build & Deploy Agent:

![AWS EC2 Instances and Target Tag](img/01-aws-ec2-instances-and-target-tag.png)

---

## 🔄 CI/CD Pipeline

We use a **Jenkins Declarative Pipeline (`Jenkinsfile`)** stored directly in this repository, triggered automatically on every push to `main` via **GitHub Webhook**.

### Pipeline Workflow (`Jenkinsfile`)

1. **Checkout**: Pulls the latest commit from `main`.
2. **Maven Build & Test**: Runs `mvn -B clean package` (`MAVEN_OPTS=-Xmx768m`), builds the Spring Boot fat JAR, and publishes **80 JUnit test results**.
3. **SonarQube Analysis & Quality Gate**: Runs `org.sonarsource.scanner.maven:sonar-maven-plugin:sonar` and waits for SonarQube's webhook (`waitForQualityGate abortPipeline: true`).
4. **Upload JAR to Nexus**: Uploads the versioned `.jar` (`4.0.0-${BUILD_NUMBER}`) to `petclinic-maven` via Nexus's REST API.
5. **Docker Build & Push**: Builds a non-root `eclipse-temurin:17-jre-alpine` image (`Dockerfile`), tags it with `${BUILD_NUMBER}` and `latest`, and pushes both to Nexus Docker Registry (`:8082`).
6. **Deploy with Ansible**: Runs `ansible-playbook playbook.yml` using `amazon.aws.aws_ec2` dynamic inventory, pulls the `${BUILD_NUMBER}` image on the target server, restarts the container, and verifies `HTTP 200` on `localhost:8080`.
7. **Post Cleanup**: Removes temporary build images on the agent (`docker image prune -f`) to preserve disk space.

![GitHub Webhook Triggered Build](img/14-jenkins-build-github-push.png)

---

## ✅ Runtime Verification

### Pipeline & Quality Gate Overview
Jenkins confirms all **80 tests passed** and the **SonarQube Quality Gate** status is **`Passed`**.

![Jenkins Pipeline Overview](img/15-jenkins-pipeline-overview.png)

### SonarQube Code Quality Dashboard
Shows **`Passed`** Quality Gate status with **`89.2%` test coverage** and **`0.0%` code duplications**.

![SonarQube PetClinic Dashboard](img/18-sonarqube-petclinic-dashboard.png)

### Sonatype Nexus Artifacts (`.jar` & Docker Images)
Both the versioned Maven `.jar` packages (`petclinic-maven`) and tagged Docker images (`petclinic-docker`) are stored in Nexus:

![Nexus Maven2 Artifacts](img/19-nexus-maven2-artifacts.png)
![Nexus Docker Images](img/20-nexus-docker-images.png)

### Container Status & Live Application (`t3.micro`)
`docker ps` on the Target Server confirms the tagged container is up on port `8080`, and Spring PetClinic loads live in the browser:

![Target Server Docker Container](img/16-target-server-docker-ps.png)
![Live PetClinic Website](img/17-live-petclinic-app.png)

---

## 🚀 Deployment Strategy

We use **AWS Dynamic Inventory (`amazon.aws.aws_ec2`)** with **Ansible** for scalable, zero-hardcoded-IP deployments:

1. **Tag-Based Discovery**: Ansible queries AWS (`us-east-2`) for all running EC2 instances tagged `Role=petclinic-target` using their **private VPC IP**.
2. **Versioned Pulls**: Each deployment pulls the exact `${BUILD_NUMBER}` Docker image from Nexus (`172.31.46.126:8082/spring-petclinic:${BUILD_NUMBER}`), rather than relying on mutable `latest` tags.
3. **Health-Checked Rollout**: Ansible stops the previous container, starts the new one, prunes old images on the `t3.micro`, and polls `http://localhost:8080` via `ansible.builtin.uri` until it returns `HTTP 200`.

This lets us scale to multiple target servers simply by launching new EC2 instances with the `Role=petclinic-target` tag—no inventory or pipeline edits required.

---

## 📖 Documentation & Repository Structure

* **[Beginner's Reference Guide](docs/beginner-guide.md)** — Plain-English guide to every tool, key concepts, build order, and common mistakes to avoid.
* **[Infrastructure & Tools Setup Guide](docs/setup.md)** — Complete EC2 specs, swap, SonarQube, Nexus, IAM role, and Jenkins configuration.
* **[CI/CD Flow & Troubleshooting Guide](docs/cicd-flow.md)** — `Dockerfile`, Ansible dynamic inventory, `Jenkinsfile` stages, and real issues solved.

```text
.
├── Jenkinsfile             # Declarative CI/CD pipeline
├── Dockerfile              # Non-root Alpine JRE 17 container image
├── .dockerignore           # Excludes non-runtime files from Docker build context
├── pom.xml                 # Maven build configuration
├── src/                    # Spring PetClinic Java source & tests
├── ansible/
│   ├── ansible.cfg         # Privilege escalation & aws_ec2 plugin config
│   ├── aws_ec2.yml         # AWS EC2 dynamic inventory (tag:Role=petclinic-target)
│   └── playbook.yml        # Pulls image from Nexus, restarts container, checks HTTP 200
├── docs/
│   ├── beginner-guide.md   # Plain-English beginner's reference & checklist
│   ├── setup.md            # Infrastructure & tools setup guide
│   └── cicd-flow.md        # End-to-end CI/CD flow & troubleshooting
└── img/                    # Verified setup & pipeline screenshots (01–21)
```

---

## 🛠️ Tech Stack

* **Application**: [Spring PetClinic](https://github.com/spring-projects/spring-petclinic) (Java 17, Spring Boot)
* **CI/CD Orchestrator**: [Jenkins](https://www.jenkins.io/) + GitHub Webhooks
* **Build Tool**: [Apache Maven](https://maven.apache.org/)
* **Code Quality**: [SonarQube](https://www.sonarsource.com/products/sonarqube/)
* **Artifact & Docker Registry**: [Sonatype Nexus Repository](https://www.sonatype.com/products/sonatype-nexus-repository)
* **Containerization**: [Docker](https://www.docker.com/)
* **Configuration & Deployment**: [Ansible](https://www.ansible.com/) (`amazon.aws.aws_ec2`)
* **Cloud**: AWS (EC2, IAM)

---

## 👤 Author

**Yashashav Goyal**

<a href="https://github.com/YashashavGoyal">
  <img src="https://img.shields.io/badge/GitHub-100000?style=for-the-badge&logo=github&logoColor=white" alt="GitHub" />
</a>
<a href="https://linkedin.com/in/yashashavgoyal">
  <img src="https://img.shields.io/badge/LinkedIn-0077B5?style=for-the-badge&logo=linkedin&logoColor=white" alt="LinkedIn" />
</a>
<a href="https://twitter.com/YashashavGoyal">
  <img src="https://img.shields.io/badge/Twitter-1DA1F2?style=for-the-badge&logo=twitter&logoColor=white" alt="Twitter" />
</a>

## 📄 License

This project is licensed under the **Apache License 2.0** — see [LICENSE.txt](LICENSE.txt) for details.
