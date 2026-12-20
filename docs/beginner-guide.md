# Beginner's Reference Guide: Building This CI/CD Pipeline

If you are new to DevOps and want to build a complete, production-style CI/CD pipeline from scratch, this guide explains **what each tool does**, **why it is wired this way**, and the **exact order** to build it without getting stuck.

---

## 1. What Each Tool Does (In Plain English)

| Tool | Simple Explanation |
| :--- | :--- |
| **GitHub Webhook** | Sends an automatic HTTP notification to Jenkins the moment you `git push` code, so you never have to click "Build Now" manually. |
| **Jenkins Controller** | The "manager" server. It reads `Jenkinsfile` from your repo and tells the agent what to run and in what order. |
| **Jenkins Agent** | The "worker" server where actual commands (`mvn`, `docker`, `ansible-playbook`) execute. |
| **Maven** | Compiles Java code, downloads dependencies from Maven Central, runs unit tests, and packages everything into a single runnable `.jar` file. |
| **SonarQube** | Inspects your source code for bugs, security vulnerabilities, code smells, and test coverage. If code fails your **Quality Gate**, it stops the pipeline before deployment. |
| **Sonatype Nexus** | Your private storage warehouse. Here it stores **two** things: your compiled Java `.jar` files (`maven2` repo) and your built Docker images (`docker` repo). |
| **Docker** | Packages your `.jar` + Java 17 Runtime into a portable container image so the app runs identically anywhere. |
| **Ansible** | Connects to your Target Server(s) over SSH and deploys the new Docker container automatically—even discovering servers dynamically via AWS tags. |

---

## 2. Key Concepts Beginners Often Miss

### Server vs. Jenkins Agent
- **Jenkins Agent** = runs commands (`build-deploy-agent`).
- **SonarQube** and **Nexus** = **Servers** (not Jenkins agents!). Your Build Agent sends scan reports to SonarQube (`:9000`) and pushes `.jar`/Docker images to Nexus (`:8081` / `:8082`) over the network.

### Why Single-Stage `Dockerfile` Instead of Multi-Stage?
- In a standalone Docker project, multi-stage builds compile the app inside Docker.
- In a **Jenkins pipeline**, Maven **already** compiled and tested the `.jar` (and SonarQube scanned that exact build). Re-compiling inside Docker would do the same work twice and waste time and disk space.

### Why Private IPs Instead of Public IPs Between EC2s?
- AWS **Public IPs change** whenever you stop and start an EC2 instance (unless you pay for Elastic IPs).
- **Private IPs stay fixed**, stay inside AWS's private network (faster + free), and are safer.

### Why Deploy with `${BUILD_NUMBER}` Instead of `latest`?
- If you always pull `:latest`, Docker may use a cached old image or make rollbacks impossible.
- Tagging and deploying `${BUILD_NUMBER}` (e.g., `spring-petclinic:6`) gives you an exact, immutable version for every build.

### Why Store `NEXUS_URL` in Jenkins Instead of `Jenkinsfile`?
- Keeping environment IPs/URLs in **Jenkins Global Properties** (and secrets in **Jenkins Credentials**) keeps your `Jenkinsfile` portable and free of hardcoded infrastructure details.

---

## 3. Step-by-Step Build Order (From Zero to Live)

Follow this order if you are building your own version:

1. **Fork & Test Locally First**
   - Fork a simple Maven Java app (like `spring-petclinic`) and test building/running its `Dockerfile` locally before touching Jenkins.
2. **Prepare Your Servers**
   - Add swap space (`1.5–3 GB`) if using small EC2s (`t3.micro` / `t3.small`).
   - Install **JDK** (not just JRE!) + **Maven** + **Docker** + **Ansible** on the build/deploy agent.
   - Install **Docker** on the target server.
3. **Set Up SonarQube & Nexus**
   - Start SonarQube (`vm.max_map_count=524288` on Linux host), generate an analysis token, and add the Jenkins webhook.
   - Start Nexus with ports `8081` and `8082` exposed, create `maven2 (hosted)` + `docker (hosted)` repos (`Allow redeploy`), and activate the **Docker Bearer Token Realm**.
   - Add `"insecure-registries": ["<NEXUS_PRIVATE_IP>:8082"]` to `/etc/docker/daemon.json` on both the build agent and target server.
4. **Configure Jenkins**
   - Connect your agent node and assign labels (`maven docker ansible`).
   - Add Credentials (`sonarqube-token`, `nexus-creds`, `ansible-agent-ssh`).
   - Configure SonarQube Server + Global Environment Variables (`NEXUS_URL`, `NEXUS_DOCKER_REGISTRY`).
5. **Add Pipeline Files to Your Repo**
   - Add `Dockerfile` (non-root user) + `.dockerignore`.
   - Add `ansible/` (`ansible.cfg`, `aws_ec2.yml`, `playbook.yml`) + attach `AmazonEC2ReadOnlyAccess` IAM role to your Ansible EC2 + tag your target EC2 (`Role=petclinic-target`).
   - Add `Jenkinsfile` at the repo root.
6. **Wire GitHub Webhook & Test**
   - Create a Jenkins **Pipeline** job (*Pipeline script from SCM*) with *GitHub hook trigger for GITScm polling*.
   - Add the GitHub Webhook (`http://<JENKINS_IP>:8080/github-webhook/`).
   - Push a commit and watch every stage run automatically!

---

## 4. Top 6 Beginner Mistakes (And How to Avoid Them)

1. **Installing `openjdk-jre` instead of `openjdk-jdk` on the build agent:** Maven needs `javac` from a **JDK** to compile Java code.
2. **Forgetting `vm.max_map_count=524288` on the SonarQube host:** SonarQube's Elasticsearch will crash on startup without it.
3. **Not reconnecting the Jenkins agent after `usermod -aG docker`:** Existing SSH sessions don't pick up new Linux groups—always **Disconnect & Relaunch** the node in Jenkins UI.
4. **Forgetting `Docker Bearer Token Realm` in Nexus:** `docker login` to Nexus fails with `401 Unauthorized` until this realm is enabled.
5. **Forgetting `Allow redeploy` on Nexus Docker repo:** Pushing `:latest` a second time fails if `Disable redeploy` is left on.
6. **Leaving hardcoded secrets or IPs in Git:** Always use Jenkins **Credentials** for passwords/keys/tokens and **Global Environment Variables** for URLs.

---

## Where to Go Next
- For exact commands and screenshots of every step, see **[Infrastructure & Tools Setup Guide](setup.md)**.
- For detailed file explanations and troubleshooting, see **[CI/CD Flow & Implementation Walkthrough](cicd-flow.md)**.
