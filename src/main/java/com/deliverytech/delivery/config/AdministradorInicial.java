package com.deliverytech.delivery.config;

import com.deliverytech.delivery.model.Role;
import com.deliverytech.delivery.model.User;
import com.deliverytech.delivery.repository.UserRepository;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.ApplicationArguments;
import org.springframework.boot.ApplicationRunner;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Component;

import java.util.Set;

/**
 * Cria o primeiro administrador a partir de ADMIN_EMAIL e ADMIN_PASSWORD.
 * Só age quando ainda não existe nenhum administrador e nunca promove uma conta existente.
 */
@Component
public class AdministradorInicial implements ApplicationRunner {

    private static final Logger logger = LoggerFactory.getLogger(AdministradorInicial.class);
    private static final int TAMANHO_MINIMO_SENHA = 12;

    private final UserRepository userRepository;
    private final PasswordEncoder passwordEncoder;
    private final String email;
    private final String senha;

    public AdministradorInicial(UserRepository userRepository, PasswordEncoder passwordEncoder,
                                @Value("${ADMIN_EMAIL:}") String email,
                                @Value("${ADMIN_PASSWORD:}") String senha) {
        this.userRepository = userRepository;
        this.passwordEncoder = passwordEncoder;
        this.email = email.trim();
        this.senha = senha;
    }

    @Override
    public void run(ApplicationArguments args) {
        if (userRepository.contarPorPerfil(Role.ADMIN) > 0) {
            return;
        }
        if (email.isEmpty() || senha.isBlank()) {
            logger.warn("Nenhum administrador cadastrado. Defina ADMIN_EMAIL e ADMIN_PASSWORD para criar o primeiro.");
            return;
        }
        if (senha.length() < TAMANHO_MINIMO_SENHA) {
            throw new IllegalStateException("ADMIN_PASSWORD deve ter no mínimo " + TAMANHO_MINIMO_SENHA + " caracteres.");
        }
        if (userRepository.existsByEmail(email)) {
            logger.error("ADMIN_EMAIL já pertence a uma conta comum. Use outro email para o administrador.");
            return;
        }
        userRepository.save(new User("Administrador", email, passwordEncoder.encode(senha), Set.of(Role.ADMIN), null));
        logger.info("Primeiro administrador criado.");
    }
}
