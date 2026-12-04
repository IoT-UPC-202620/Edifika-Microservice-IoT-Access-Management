package com.edifika.access.access.infrastructure.persistence.schema;

import com.edifika.access.access.domain.model.valueobjects.DeviceCapability;
import com.edifika.access.access.domain.model.valueobjects.DeviceType;
import lombok.extern.slf4j.Slf4j;
import org.springframework.boot.ApplicationArguments;
import org.springframework.boot.ApplicationRunner;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Component;

import java.util.Arrays;
import java.util.stream.Collectors;

/**
 * Keeps the CHECK constraints Hibernate generates for enum columns in step with the enums.
 * ddl-auto=update creates them with the values of the first run and never widens them, so a new
 * device type (IRRIGATION) or capability would be rejected on insert in an existing database.
 */
@Slf4j
@Component
public class EnumConstraintInitializer implements ApplicationRunner {

    private final JdbcTemplate jdbcTemplate;

    public EnumConstraintInitializer(JdbcTemplate jdbcTemplate) {
        this.jdbcTemplate = jdbcTemplate;
    }

    @Override
    public void run(ApplicationArguments args) {
        widen("iot_devices", "device_type", DeviceType.values());
        widen("iot_device_capabilities", "capability", DeviceCapability.values());
    }

    private void widen(String table, String column, Enum<?>[] values) {
        String constraint = table + "_" + column + "_check";
        String allowed = Arrays.stream(values).map(v -> "'" + v.name() + "'").collect(Collectors.joining(", "));
        try {
            jdbcTemplate.execute("ALTER TABLE " + table + " DROP CONSTRAINT IF EXISTS " + constraint);
            jdbcTemplate.execute("ALTER TABLE " + table + " ADD CONSTRAINT " + constraint
                    + " CHECK (" + column + " IN (" + allowed + "))");
            log.info("{}.{} accepts: {}", table, column, allowed);
        } catch (Exception ex) {
            log.warn("Could not update {}: {}", constraint, ex.getMessage());
        }
    }
}
