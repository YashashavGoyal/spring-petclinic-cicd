pipeline {
    agent { label 'maven && docker && ansible' }

    options {
        buildDiscarder(logRotator(numToKeepStr: '10'))
        disableConcurrentBuilds()
    }

    environment {
        NEXUS_MAVEN_REPO = 'petclinic-maven'
        IMAGE_NAME       = 'spring-petclinic'
        IMAGE_TAG        = "${BUILD_NUMBER}"
        SONAR_SERVER     = 'sonarqube'
        MAVEN_OPTS       = '-Xmx768m'
    }

    stages {
        stage('Checkout') {
            steps {
                checkout scm
            }
        }

        stage('Maven Build & Test') {
            steps {
                sh 'mvn -B clean package'
            }
            post {
                always {
                    junit testResults: '**/target/surefire-reports/*.xml', allowEmptyResults: true
                }
            }
        }

        stage('SonarQube Analysis') {
            steps {
                withSonarQubeEnv("${SONAR_SERVER}") {
                    sh 'mvn -B org.sonarsource.scanner.maven:sonar-maven-plugin:sonar -Dsonar.projectKey=spring-petclinic'
                }
            }
        }

        stage('Quality Gate') {
            steps {
                timeout(time: 5, unit: 'MINUTES') {
                    waitForQualityGate abortPipeline: true
                }
            }
        }

        stage('Upload JAR to Nexus') {
            steps {
                withCredentials([usernamePassword(
                    credentialsId: 'nexus-creds',
                    usernameVariable: 'NEXUS_USER',
                    passwordVariable: 'NEXUS_PASS'
                )]) {
                    sh '''
                        JAR_FILE=$(ls target/spring-petclinic-*.jar | head -n 1)
                        curl -f -u "$NEXUS_USER:$NEXUS_PASS" \
                          -F "maven2.groupId=org.springframework.samples" \
                          -F "maven2.artifactId=spring-petclinic" \
                          -F "maven2.version=4.0.0-${IMAGE_TAG}" \
                          -F "maven2.asset1=@${JAR_FILE}" \
                          -F "maven2.asset1.extension=jar" \
                          "${NEXUS_URL}/service/rest/v1/components?repository=${NEXUS_MAVEN_REPO}"
                    '''
                }
            }
        }

        stage('Docker Build & Push') {
            steps {
                withCredentials([usernamePassword(
                    credentialsId: 'nexus-creds',
                    usernameVariable: 'NEXUS_USER',
                    passwordVariable: 'NEXUS_PASS'
                )]) {
                    sh '''
                        echo "$NEXUS_PASS" | docker login "${NEXUS_DOCKER_REGISTRY}" -u "$NEXUS_USER" --password-stdin
                        docker build -t "${NEXUS_DOCKER_REGISTRY}/${IMAGE_NAME}:${IMAGE_TAG}" .
                        docker tag "${NEXUS_DOCKER_REGISTRY}/${IMAGE_NAME}:${IMAGE_TAG}" "${NEXUS_DOCKER_REGISTRY}/${IMAGE_NAME}:latest"
                        docker push "${NEXUS_DOCKER_REGISTRY}/${IMAGE_NAME}:${IMAGE_TAG}"
                        docker push "${NEXUS_DOCKER_REGISTRY}/${IMAGE_NAME}:latest"
                        docker logout "${NEXUS_DOCKER_REGISTRY}"
                    '''
                }
            }
        }

        stage('Deploy with Ansible') {
            steps {
                dir('ansible') {
                    withCredentials([
                        sshUserPrivateKey(credentialsId: 'ansible-agent-ssh', keyFileVariable: 'SSH_KEY'),
                        usernamePassword(credentialsId: 'nexus-creds', usernameVariable: 'NEXUS_USER', passwordVariable: 'NEXUS_PASS')
                    ]) {
                        sh '''
                            ansible-playbook playbook.yml \
                              --private-key "$SSH_KEY" \
                              -e "nexus_docker_registry=${NEXUS_DOCKER_REGISTRY}" \
                              -e "image_name=${IMAGE_NAME}" \
                              -e "image_tag=${IMAGE_TAG}" \
                              -e "nexus_user=$NEXUS_USER" \
                              -e "nexus_password=$NEXUS_PASS"
                        '''
                    }
                }
            }
        }
    }

    post {
        always {
            sh '''
                docker rmi "${NEXUS_DOCKER_REGISTRY}/${IMAGE_NAME}:${IMAGE_TAG}" "${NEXUS_DOCKER_REGISTRY}/${IMAGE_NAME}:latest" || true
                docker image prune -f || true
            '''
        }
    }
}
