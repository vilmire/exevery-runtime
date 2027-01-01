// Copyright 2026 Exevery
#pragma once

/* A small byte-oriented LZ77 coder for keeping shader bytecode in memory at a
 * fraction of its size.
 *
 * A stream is a run of sequences. Each starts with a token byte: the high
 * four bits are the number of literal bytes that follow, the low four bits the
 * length of the match after them less MinMatch. A field of 15 continues in
 * further bytes, each added to it, until one is below 255. Then come the
 * literals, then the match's distance back (two bytes, little endian, 1 to
 * 65535) and the match length's continuation bytes. The last sequence has
 * literals only and ends the stream: it carries no distance.
 */

#include <cstddef>
#include <cstdint>
#include <cstring>
#include <vector>

namespace dxmt::lz {

constexpr size_t MinMatch = 4;
constexpr size_t MaxDistance = 65535;

namespace detail {

inline void
put_length(std::vector<uint8_t> &out, size_t n) {
  while (n >= 255) {
    out.push_back(255);
    n -= 255;
  }
  out.push_back((uint8_t)n);
}

inline uint32_t
read32(const uint8_t *p) {
  uint32_t v;
  memcpy(&v, p, 4);
  return v;
}

inline uint32_t
hash4(uint32_t v) {
  return (v * 2654435761u) >> 20; /* 12 bits */
}

inline void
emit(std::vector<uint8_t> &out, const uint8_t *lit, size_t lit_len, size_t distance, size_t match_len) {
  size_t m = match_len ? match_len - MinMatch : 0;
  uint8_t token = (uint8_t)((lit_len < 15 ? lit_len : 15) << 4 | (match_len ? (m < 15 ? m : 15) : 0));
  out.push_back(token);
  if (lit_len >= 15)
    put_length(out, lit_len - 15);
  out.insert(out.end(), lit, lit + lit_len);
  if (!match_len)
    return;
  out.push_back((uint8_t)(distance & 0xff));
  out.push_back((uint8_t)(distance >> 8));
  if (m >= 15)
    put_length(out, m - 15);
}

} // namespace detail

/* Compresses `size` bytes into `out` (replacing its contents). Matches are
   found through hash chains (up to ChainDepth earlier positions with the same
   four bytes, within the window) and taken lazily: when the next position
   starts a longer match, a literal is emitted instead. Compression happens
   once per shader; the format, and so decoding, does not depend on this. */
#ifndef DXMT_LZ_CHAIN_DEPTH
#define DXMT_LZ_CHAIN_DEPTH 8
#endif
#ifndef DXMT_LZ_HASH_BITS
#define DXMT_LZ_HASH_BITS 12
#endif
constexpr unsigned ChainDepth = DXMT_LZ_CHAIN_DEPTH;

inline void
compress(const void *data, size_t size, std::vector<uint8_t> &out) {
  const uint8_t *src = (const uint8_t *)data, *end = src + size;
  out.clear();
  out.reserve(size / 2 + 16);
  constexpr uint32_t None = UINT32_MAX;
  constexpr unsigned HashBits = DXMT_LZ_HASH_BITS;
  /* Per thread and reused: a shader is a few kilobytes, and allocating and
     clearing the tables for each one cost more than matching it. A chain
     entry is only followed from a head written for this input, and every
     position is written before it can be reached, so prev needs no clearing. */
  thread_local std::vector<uint32_t> head, prev;
  head.assign(1u << HashBits, None);
  if (prev.size() < size)
    prev.resize(size);
  auto hash = [](uint32_t v) { return (v * 2654435761u) >> (32 - DXMT_LZ_HASH_BITS); };
  auto insert = [&](size_t pos) {
    uint32_t h = hash(detail::read32(src + pos));
    prev[pos] = head[h];
    head[h] = (uint32_t)pos;
  };
  /* How far a and b agree, up to `limit` bytes, eight at a time. */
  auto agree = [](const uint8_t *a, const uint8_t *b, size_t limit) {
    size_t n = 0;
    while (n + 8 <= limit) {
      uint64_t x, y;
      memcpy(&x, a + n, 8);
      memcpy(&y, b + n, 8);
      if (x != y)
        return n + (size_t)(__builtin_ctzll(x ^ y) >> 3);
      n += 8;
    }
    while (n < limit && a[n] == b[n])
      n++;
    return n;
  };
  /* The longest match for `pos` among its chain, or 0. */
  auto longest = [&](size_t pos, size_t &distance) -> size_t {
    size_t best = 0, limit = size - pos;
    uint32_t v = detail::read32(src + pos);
    uint32_t cand = head[hash(v)];
    for (unsigned depth = 0; cand != None && depth < ChainDepth; depth++, cand = prev[cand]) {
      if (pos - cand > MaxDistance)
        break;
      const uint8_t *m = src + cand;
      if (detail::read32(m) != v || (best && m[best] != src[pos + best]))
        continue;
      size_t len = agree(m, src + pos, limit);
      if (len > best) {
        best = len;
        distance = pos - cand;
        if (len == limit)
          break;
      }
    }
    return best;
  };
  /* Positions inside a long match go into the chains only at its start and
     end: it is where the next matches start, and inserting every byte of a
     long run cost more than it found. */
  auto insert_match = [&](size_t from, size_t len, size_t limit) {
    size_t stop = from + len;
    if (stop > limit)
      stop = limit;
    if (len <= 32) {
      for (size_t i = from; i < stop; i++)
        insert(i);
      return;
    }
    for (size_t i = from; i < from + 8 && i < stop; i++)
      insert(i);
    for (size_t i = stop >= 8 ? stop - 8 : from; i < stop; i++)
      if (i >= from + 8)
        insert(i);
  };
  const uint8_t *anchor = src;
  size_t pos = 0;
  /* The last MinMatch bytes stay literal: a match is found by reading four. */
  const size_t match_limit = size >= MinMatch ? size - MinMatch : 0;
  size_t len = 0, distance = 0;
  bool have = false; /* len/distance already found for pos */
  while (pos < match_limit) {
    if (!have)
      len = longest(pos, distance);
    have = false;
    if (len < MinMatch) {
      insert(pos);
      pos++;
      continue;
    }
    insert(pos);
    /* Lazy: a longer match starting at the next byte wins over this one. */
    if (len < 32 && pos + 1 < match_limit) {
      size_t d2 = 0, len2 = longest(pos + 1, d2);
      if (len2 > len + 1) {
        pos++;
        len = len2;
        distance = d2;
        have = true;
        continue;
      }
    }
    detail::emit(out, anchor, src + pos - anchor, distance, len);
    insert_match(pos + 1, len - 1, match_limit);
    pos += len;
    anchor = src + pos;
  }
  detail::emit(out, anchor, end - anchor, 0, 0);
}

/* Decompresses `in` into `out`, which must be exactly `size` bytes. False on
   any malformed or truncated stream; never reads or writes out of bounds. */
inline bool
decompress(const uint8_t *in, size_t in_size, void *out_, size_t size) {
  uint8_t *out = (uint8_t *)out_;
  const uint8_t *ip = in, *iend = in + in_size;
  size_t op = 0;
  auto get_length = [&](size_t n, size_t &result) {
    if (n == 15) {
      uint8_t b;
      do {
        if (ip >= iend)
          return false;
        b = *ip++;
        n += b;
      } while (b == 255);
    }
    result = n;
    return true;
  };
  while (ip < iend) {
    uint8_t token = *ip++;
    size_t lit;
    if (!get_length(token >> 4, lit) || lit > (size_t)(iend - ip) || lit > size - op)
      return false;
    memcpy(out + op, ip, lit);
    ip += lit;
    op += lit;
    if (ip == iend)
      return op == size && (token & 15) == 0;
    if (iend - ip < 2)
      return false;
    size_t distance = ip[0] | (size_t)ip[1] << 8;
    ip += 2;
    size_t len;
    if (!get_length(token & 15, len))
      return false;
    len += MinMatch;
    if (!distance || distance > op || len > size - op)
      return false;
    /* Byte by byte: a match may overlap the bytes it produces. */
    for (size_t i = 0; i < len; i++, op++)
      out[op] = out[op - distance];
  }
  return op == size;
}

} // namespace dxmt::lz
