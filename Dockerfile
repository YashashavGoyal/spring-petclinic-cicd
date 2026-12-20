FROM eclipse-temurin:17-jre-alpine

RUN addgroup -S appgroup && adduser -S appuser -G appgroup

WORKDIR /app

# Copy the Spring Boot fat JAR built by Maven
COPY --chown=appuser:appgroup target/spring-petclinic-*.jar app.jar

USER appuser

# Cap JVM heap for t3.micro (1 GB RAM)
ENV JAVA_TOOL_OPTIONS="-Xmx350m -Xms128m"

EXPOSE 8080

ENTRYPOINT ["java", "-jar", "app.jar"]
