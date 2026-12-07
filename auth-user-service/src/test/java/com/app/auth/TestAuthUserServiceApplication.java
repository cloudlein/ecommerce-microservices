package com.app.auth;

import org.springframework.boot.SpringApplication;

public class TestAuthUserServiceApplication {

    public static void main(String[] args) {
        SpringApplication.from(AuthUserServiceApplication::main).with(TestcontainersConfiguration.class).run(args);
    }

}
