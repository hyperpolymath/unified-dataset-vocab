/* SPDX-License-Identifier: MPL-2.0 */
/* UnifiedDatasetVocab FFI — C interface to ffi/zig/src/main.zig.
 * The handle is opaque: create it with unified_dataset_vocab_init(),
 * release it with unified_dataset_vocab_free(), never dereference it. */
#ifndef UNIFIED_DATASET_VOCAB_H
#define UNIFIED_DATASET_VOCAB_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct unified_dataset_vocab_handle unified_dataset_vocab_handle;

/* Result codes (match the Zig Result enum and the Idris2 ABI). */
enum {
    UNIFIED_DATASET_VOCAB_OK = 0,
    UNIFIED_DATASET_VOCAB_ERROR = 1,
    UNIFIED_DATASET_VOCAB_INVALID_PARAM = 2,
    UNIFIED_DATASET_VOCAB_OUT_OF_MEMORY = 3,
    UNIFIED_DATASET_VOCAB_NULL_POINTER = 4
};

unified_dataset_vocab_handle *unified_dataset_vocab_init(void);
void unified_dataset_vocab_free(unified_dataset_vocab_handle *handle);
int32_t unified_dataset_vocab_process(unified_dataset_vocab_handle *handle,
                                      uint32_t input);
const char *unified_dataset_vocab_get_string(
    unified_dataset_vocab_handle *handle);
void unified_dataset_vocab_free_string(const char *str);
int32_t unified_dataset_vocab_process_array(
    unified_dataset_vocab_handle *handle, const uint8_t *buffer,
    uint32_t len);
const char *unified_dataset_vocab_last_error(void);
const char *unified_dataset_vocab_version(void);
const char *unified_dataset_vocab_build_info(void);
int32_t unified_dataset_vocab_register_callback(
    unified_dataset_vocab_handle *handle,
    uint32_t (*callback)(uint64_t, uint32_t));
uint32_t unified_dataset_vocab_is_initialized(
    unified_dataset_vocab_handle *handle);

#ifdef __cplusplus
}
#endif

#endif /* UNIFIED_DATASET_VOCAB_H */
