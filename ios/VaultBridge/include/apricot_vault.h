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

/// Runs one Google Drive sync step on a folder of desktop files, see
/// src/sync.rs. `request` and the answer are JSON. The caller owns `answer`
/// and returns it to apricot_vault_free, because it can hold secrets.
void apricot_sync(const uint8_t *_Nullable request, size_t request_count,
                  uint8_t *_Nullable *_Nonnull answer, size_t *_Nonnull answer_count);

/// Erases and frees the result of apricot_vault_open or apricot_sync.
void apricot_vault_free(uint8_t *_Nullable plain, size_t count);

#endif
