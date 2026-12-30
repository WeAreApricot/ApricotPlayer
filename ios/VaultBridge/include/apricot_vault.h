#ifndef APRICOT_VAULT_H
#define APRICOT_VAULT_H

#include <stddef.h>
#include <stdint.h>

#define APRICOT_VAULT_OK 0
#define APRICOT_VAULT_LOCKED 1
#define APRICOT_VAULT_DAMAGED 2

/// Decrypts one `.apricot` backup with its password or recovery key (UTF-8).
/// `header` is the envelope's header as JSON, `data` its decoded data.
/// Slow and memory-hard on purpose. On success the caller owns `plain` and
/// returns it to apricot_vault_free. Otherwise `plain` is NULL.
int32_t apricot_vault_open(const uint8_t *_Nullable header, size_t header_count,
                           const uint8_t *_Nullable data, size_t data_count,
                           const uint8_t *_Nullable secret, size_t secret_count,
                           uint8_t *_Nullable *_Nonnull plain, size_t *_Nonnull plain_count);

/// Erases and frees the result of apricot_vault_open.
void apricot_vault_free(uint8_t *_Nullable plain, size_t count);

#endif
