FROM eclipse-temurin:17-jre-alpine

WORKDIR /app

# Copy the Spring Boot fat JAR built by Maven
COPY target/spring-petclinic-*.jar app.jar

# Cap JVM heap for t3.micro (1 GB RAM)
ENV JAVA_TOOL_OPTIONS="-Xmx350m -Xms128m"

EXPOSE 8080

ENTRYPOINT ["java", "-jar", "app.jar"]
