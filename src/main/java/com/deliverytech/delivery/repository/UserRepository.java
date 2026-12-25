package com.deliverytech.delivery.repository;

import com.deliverytech.delivery.model.Role;
import com.deliverytech.delivery.model.User;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import org.springframework.stereotype.Repository;
import java.util.Optional;

@Repository
public interface UserRepository extends JpaRepository<User, Long> {
    
    /**
     * Busca usuário por email
     */
    Optional<User> findByEmail(String email);

    /**
     * Verifica se existe usuário com o email
     */
    boolean existsByEmail(String email);
    
    /**
     * Busca usuários ativos (campo 'ativo' no modelo)
     */
    java.util.List<User> findByAtivoTrue();

    /**
     * Conta usuários que têm o perfil
     */
    @Query("select count(u) from User u where :role member of u.roles")
    long contarPorPerfil(@Param("role") Role role);
}