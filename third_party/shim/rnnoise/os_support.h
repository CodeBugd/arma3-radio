/* Missing from the RNNoise 0.2 tarball (it comes from Opus): the few helpers vec.h uses. */
#ifndef OS_SUPPORT_H
#define OS_SUPPORT_H
#include <string.h>
#include <stdlib.h>
#define OPUS_COPY(dst, src, n) (memcpy((dst), (src), (n)*sizeof(*(dst)) + 0*((dst)-(src)) ))
#define OPUS_MOVE(dst, src, n) (memmove((dst), (src), (n)*sizeof(*(dst)) + 0*((dst)-(src)) ))
#define OPUS_CLEAR(dst, n) (memset((dst), 0, (n)*sizeof(*(dst))))
static inline void *opus_alloc(size_t size) { return malloc(size); }
static inline void opus_free(void *ptr) { free(ptr); }
#endif
