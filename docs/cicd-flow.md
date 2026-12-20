# End-to-End CI/CD Flow & Implementation Walkthrough

This document explains how the repository, containerization, dynamic Ansible deployment, and Jenkins pipeline were built and wired together—plus key issues solved along the way.

---

## 1. Repository Preparation & Cleanup

Starting from a fork of `spring-projects/spring-petclinic`:
- Removed unused Gradle files (`gradle/`, `build.gradle`, `gradlew*`, `settings.gradle`), upstream GitHub Actions (`.github/`), `.devcontainer/`, `.gitpod.yml`, `k8s/`, and `docker-compose.yml`.
- Removed `MySqlIntegrationTests.java` and `PostgresIntegrationTests.java` from `src/test/` because the deployment uses PetClinic's built-in **H2 in-memory database** (avoiding heavy MySQL/Postgres Docker pulls during CI tests).
- Kept all **80 unit & H2 integration tests**, `pom.xml`, and `src/`.

---

## 2. Containerization (`Dockerfile` & `.dockerignore`)

We package the compiled Spring Boot fat JAR into a slim Alpine JRE 17 image running as a **non-root user** (`appuser:appgroup`), with JVM heap capped for the `t3.micro` (1 GB RAM) target server:

- **Base image:** `eclipse-temurin:17-jre-alpine`
- **Security:** Dedicated `appuser` owns `/app/app.jar` (`COPY --chown=appuser:appgroup`)
- **Memory cap:** `ENV JAVA_TOOL_OPTIONS="-Xmx350m -Xms128m"`
- **Build context optimization:** `.dockerignore` excludes `.git`, `src`, `.mvn`, `ansible`, `docs`, and `img` so `docker build` only receives `target/spring-petclinic-*.jar`.

*(Single-stage Docker build is used intentionally here so Maven doesn't re-compile the app a second time inside Docker after Jenkins already built and Sonar-scanned the JAR.)*

---

## 3. Ansible Dynamic Inventory & Deployment (`ansible/`)

Instead of hardcoding target server IPs in a static `inventory.ini`, Ansible discovers targets dynamically from AWS:

1. **`ansible/ansible.cfg`:**
   - Enables the `amazon.aws.aws_ec2` inventory plugin.
   - Configures `[privilege_escalation]` globally (`become = True`, `become_method = sudo`, `become_user = root`).
2. **`ansible/aws_ec2.yml`:**
   - Queries `us-east-2` for `running` EC2 instances tagged `Role=petclinic-target`.
   - Uses `private-ip-address` as the Ansible hostname so SSH traffic stays inside the AWS VPC.
   - Groups matched instances under `petclinic_targets`.
3. **`ansible/playbook.yml`:**
   - Receives `nexus_docker_registry`, `image_name`, `image_tag` (`${BUILD_NUMBER}`), `nexus_user`, and `nexus_password` from Jenkins.
   - Logs into Nexus Docker registry (`no_log: true`), pulls the exact `${BUILD_NUMBER}` image, replaces the old `spring-petclinic` container, prunes unused images (`docker image prune -af`), and polls `http://localhost:8080` via `ansible.builtin.uri` until it returns **`HTTP 200`**.

---

## 4. Declarative Jenkins Pipeline (`Jenkinsfile`)

The pipeline runs on `agent { label 'maven && docker && ansible' }` with `buildDiscarder(logRotator(numToKeepStr: '10'))` and `disableConcurrentBuilds()`:

1. **Checkout:** Pulls code from GitHub (`main` branch).
2. **Maven Build & Test:** Runs `mvn -B clean package` (`MAVEN_OPTS = '-Xmx768m'`) and records JUnit XML test results.
3. **SonarQube Analysis:** Executes `mvn -B org.sonarsource.scanner.maven:sonar-maven-plugin:sonar -Dsonar.projectKey=spring-petclinic` inside `withSonarQubeEnv('sonarqube')`.
4. **Quality Gate:** Waits up to 5 minutes for SonarQube's webhook callback (`waitForQualityGate abortPipeline: true`).
5. **Upload JAR to Nexus:** Uploads `target/spring-petclinic-*.jar` to `petclinic-maven` using Nexus's `/service/rest/v1/components` REST API (`4.0.0-${BUILD_NUMBER}`).
6. **Docker Build & Push:** Logs into Nexus (`172.31.46.126:8082`), builds and tags `${BUILD_NUMBER}` and `latest`, pushes both, and logs out.
7. **Deploy with Ansible:** Runs `ansible-playbook playbook.yml` using Jenkins credentials (`ansible-agent-ssh` and `nexus-creds`).
8. **Post (`always`):** Removes local Docker images on the build agent (`|| true`) so its 12 GB disk stays clean.

---

## 5. Jenkins Job & GitHub Webhook Wiring

1. **Jenkins Pipeline Job:** Configured with **Pipeline script from SCM** (`Jenkinsfile`) and **GitHub hook trigger for GITScm polling**.
   ![Jenkins Pipeline Configuration](../img/12-jenkins-pipeline-config.png)
2. **GitHub Webhook:** Configured on `push` events pointing to `http://<JENKINS-PUBLIC-IP>:8080/github-webhook/`.
   ![GitHub Webhook Configuration](../img/13-github-webhook-config.png)

---

## 6. Verification & Live Results

- **GitHub Push Trigger:** Pushing a commit automatically triggers the pipeline.
  ![Build Started by GitHub Push](../img/14-jenkins-build-github-push.png)
- **Pipeline Overview:** All 80 tests pass and SonarQube Quality Gate reports **`Passed`**.
  ![Jenkins Pipeline Overview](../img/15-jenkins-pipeline-overview.png)
- **SonarQube Dashboard:** Shows `Passed` Quality Gate with `89.2%` test coverage and `0.0%` duplications.
  ![SonarQube PetClinic Dashboard](../img/18-sonarqube-petclinic-dashboard.png)
- **Nexus Maven2 Artifacts:** Versioned `.jar` packages stored under `org.springframework.samples/spring-petclinic`.
  ![Nexus Maven2 Artifacts](../img/19-nexus-maven2-artifacts.png)
- **Nexus Docker Registry:** Tagged Docker images (`4`, `5`, `6`, `latest`) stored in `petclinic-docker`.
  ![Nexus Docker Images](../img/20-nexus-docker-images.png)
- **Target Server Container:** `docker ps` confirms `172.31.46.126:8082/spring-petclinic:6` is running on port `8080`.
  ![Target Server Docker Container](../img/16-target-server-docker-ps.png)
- **Live Application:** Spring PetClinic is accessible at `http://<TARGET-PUBLIC-IP>:8080`.
  ![Live PetClinic Website](../img/17-live-petclinic-app.png)

---

## 7. Key Issues Solved During Implementation

| Issue | Root Cause | Solution |
| :--- | :--- | :--- |
| `No plugin found for prefix 'sonar'` | `pom.xml` didn't declare `sonar-maven-plugin` | Used full coordinates `org.sonarsource.scanner.maven:sonar-maven-plugin:sonar` |
| `permission denied` on `docker.sock` | Agent SSH session opened before `ubuntu` joined `docker` group | Disconnected & relaunched `agent-linux` in Jenkins |
| `connect: connection refused` on `:8082` | Nexus container didn't publish port `8082` | Recreated Nexus container with `-p 8081:8081 -p 8082:8082` |
| `redeploy is not allowed` on `:latest` | Nexus `docker (hosted)` defaults to `Disable redeploy` | Changed `petclinic-docker` Deployment policy to `Allow redeploy` |
