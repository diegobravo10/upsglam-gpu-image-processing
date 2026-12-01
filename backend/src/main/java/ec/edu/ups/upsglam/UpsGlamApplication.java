package ec.edu.ups.upsglam;

import ec.edu.ups.upsglam.config.AppProperties;
import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.boot.context.properties.EnableConfigurationProperties;

@SpringBootApplication
@EnableConfigurationProperties(AppProperties.class)
public class UpsGlamApplication {

    public static void main(String[] args) {
        SpringApplication.run(UpsGlamApplication.class, args);
    }
}
