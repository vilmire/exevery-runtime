/* Copyright 2026 Exevery */
#include "frame_policy.h"

#include <math.h>
#include <os/lock.h>
#include <stdlib.h>
#include <string.h>

struct exevery_fg_policy {
  os_unfair_lock lock;
  _Atomic(struct exevery_fg_request) *request;
  int m_user, m_eff;
  double interval, refresh;
  double fill_acc;
  /* The multiple the game's frame rate asks for, held (fg_follow_rate). */
  int level;
  double level_for, up_for, down_for;
  double up_sum, down_sum; /* what was needed meanwhile, times how long */
  int pool_m; /* auto: what the inserted-frame buffers are made for */
  double pool_spare_for;
  float budget;
  int room; /* frames in a row that a model twice the size would have kept up with too */
  double raise_at, raise_wait;
  int over_hist, over_n, calm;
  double step_up_at, step_wait; /* after the model did not keep up with a multiple */
  double retry_at, backoff;
  double fail_until, fail_wait, good_for;
  bool idle_native;
  double native_for, slow_for, quiet_for;
  int probe_left, probe_n;
  bool filling;
  double probe_sum, probe_next, probe_wait;
};

#define FG_MAX 4

/* A gap this long is a stall (loading, a hitch, a suspended Mac): nothing is
   inserted across it, and it says nothing about the game's frame rate. */
#define FG_STALL 0.25

/* Holding auto's multiple. Fewer frames are sent at once when the display has no
   room for them (fg_fill_refreshes), and within 16 game frames when the model does
   not keep up (fg_account), so these times are only for the multiple aimed at.
   Up: a quarter of a refresh more than the present multiple covers, which costs
   at most one inserted frame every four of the game's, for longer than the one or
   two seconds a heavy moment lasts, and not soon after the last change. */
#define FG_RISE_MARGIN 0.25
#define FG_RISE_AFTER 3.0
#define FG_RISE_HOLD 5.0
/* Down: longer than a light moment lasts. A game locked to 20 on 60 Hz takes
   three refreshes give or take what measuring adds, which the margin is for. */
#define FG_FALL_MARGIN 0.1
#define FG_FALL_AFTER 2.0
/* Smaller buffers only when they will do for good. */
#define FG_POOL_SPARE 30.0

/* Seconds from one probe of the game's own rate to the next (fg_native_check). */
#define FG_PROBE_EVERY 30.0
#define FG_PROBE_MOST 120.0

/* The wait after an interpolation that failed or never came back. Each try that
   fails can hold a frame up for a quarter of a second, and what causes it (no
   memory, a Mac that was suspended) lasts seconds. */
#define FG_FAIL_WAIT 2.0
#define FG_FAIL_MOST 60.0
#define FG_FAIL_FORGET 30.0

/* The most frames per game frame that may be shown at all. */
static int
fg_most(const struct exevery_fg_policy *st) {
  return st->m_user == 1 ? FG_MAX : st->m_user;
}

static int
fg_pool_multiplier(const struct exevery_fg_policy *st) {
  return st->m_user == 1 ? st->pool_m : st->m_user;
}

static struct exevery_fg_request
fg_pool_request(const struct exevery_fg_policy *st) {
  struct exevery_fg_request request = {.multiplier = fg_pool_multiplier(st)};
  memcpy(&request.token, &st->budget, sizeof(request.token));
  return request;
}

float
exevery_fg_request_budget(struct exevery_fg_request request) {
  float budget;
  memcpy(&budget, &request.token, sizeof(budget));
  return budget;
}

/* A new choice of the user is tried at once, whatever failed before it. */
static void
fg_start_choice(struct exevery_fg_policy *st, int requested) {
  st->m_user = requested;
  st->m_eff = fg_most(st);
  st->level = st->pool_m = 2;
  st->level_for = FG_RISE_HOLD; /* the first rise need not wait for it */
  st->up_for = st->down_for = st->up_sum = st->down_sum = st->pool_spare_for = 0;
  st->fill_acc = 0;
  st->quiet_for = st->slow_for = 0;
  st->probe_wait = FG_PROBE_EVERY;
  st->over_hist = st->over_n = st->calm = 0;
  st->step_up_at = st->retry_at = 0;
  st->step_wait = st->backoff = 10;
  st->fail_until = st->good_for = 0;
  st->fail_wait = FG_FAIL_WAIT;
}

struct exevery_fg_policy *
exevery_fg_create(int requested, _Atomic(struct exevery_fg_request) *request) {
  struct exevery_fg_policy *st = calloc(1, sizeof(*st));
  if (!st)
    return NULL;
  st->lock = OS_UNFAIR_LOCK_INIT;
  st->request = request;
  st->budget = 1.0f;
  st->raise_wait = 10;
  fg_start_choice(st, requested);
  atomic_init(st->request, fg_pool_request(st));
  return st;
}

void
exevery_fg_destroy(struct exevery_fg_policy *st) {
  free(st);
}

void
exevery_fg_set_multiplier(struct exevery_fg_policy *st, int requested) {
  os_unfair_lock_lock(&st->lock);
  fg_start_choice(st, requested);
  atomic_store_explicit(st->request, fg_pool_request(st), memory_order_release);
  os_unfair_lock_unlock(&st->lock);
}

/* The multiple that gives every refresh a frame, held against a frame rate that
   moves about. Counted in the time of the game's own frames, so a stall does not
   pass for a rate that lasted. */
static void
fg_follow_rate(struct exevery_fg_policy *st, double dt) {
  double need = st->interval * st->refresh;
  bool up = need > st->level + FG_RISE_MARGIN && st->level < FG_MAX;
  bool down = need <= st->level - 1 + FG_FALL_MARGIN && st->level > 2;
  st->level_for += dt;
  st->up_for = up ? st->up_for + dt : 0;
  st->up_sum = up ? st->up_sum + need * dt : 0;
  st->down_for = down ? st->down_for + dt : 0;
  st->down_sum = down ? st->down_sum + need * dt : 0;
  /* As far as the whole time asked for on average. */
  double level = 0;
  if (st->up_for >= FG_RISE_AFTER && st->level_for >= FG_RISE_HOLD)
    level = fmin(ceil(st->up_sum / st->up_for - FG_RISE_MARGIN), FG_MAX);
  else if (st->down_for >= FG_FALL_AFTER)
    level = fmax(ceil(st->down_sum / st->down_for - FG_FALL_MARGIN), 2);
  if (level) {
    st->level = (int)level;
    st->level_for = st->up_for = st->down_for = st->up_sum = st->down_sum = 0;
  }

  /* The buffers for 3 serve 4 as well (the model's session is the same), and
     those that are too large stay for a while: making new ones takes memory
     and seconds of the model's time. */
  int pool = st->level > 2 ? FG_MAX : 2;
  st->pool_spare_for = pool < st->pool_m ? st->pool_spare_for + dt : 0;
  if (pool > st->pool_m || st->pool_spare_for >= FG_POOL_SPARE)
    st->pool_m = pool;
}

/* Auto's pacing: as many frames as this game frame spans display refreshes,
   the fraction carried to the next, so 50 fps on 60 Hz gives 1,1,1,1,2... and
   every refresh gets a frame. Never more than cap (what the model keeps up
   with, or the user's choice). */
static int
fg_fill_refreshes(struct exevery_fg_policy *st, int cap) {
  if (st->interval <= 0) {
    st->fill_acc = 0;
    return 1;
  }
  st->fill_acc += st->interval * st->refresh;
  int n = (int)st->fill_acc;
  if (n < 1)
    n = 1;
  st->fill_acc -= n;
  if (st->fill_acc > 1)
    st->fill_acc = 0;
  cap = cap > 1 ? cap : 1;
  return n < cap ? n : cap;
}

/* How many frames to show per game frame now: the user's choice, less what
   the display cannot show and what the model has not kept up with. */
static int
fg_choose_multiplier(struct exevery_fg_policy *st, double now, enum exevery_fg_activity *activity) {
  if (st->m_eff < 2 && st->retry_at > 0 && now >= st->retry_at) {
    st->m_eff = 2;
    st->over_hist = st->over_n = 0;
    st->retry_at = 0;
    *activity = EXEVERY_FG_ACTIVE;
  }
  int m = st->m_eff;
  if (st->m_user == 1)
    return fg_fill_refreshes(st, m < st->level ? m : st->level);
  int fit = m;
  while (fit > 1 && st->interval > 0 && fit / st->interval > st->refresh * 1.1)
    fit--;
  /* The chosen multiple does not fit the display (2x of 36 fps is 72 on
     60 Hz): fill the refreshes the game leaves empty, as auto does, with the
     choice as the cap. */
  if (fit < m && st->interval > 0) {
    st->filling = true;
    return fg_fill_refreshes(st, m);
  }
  return fit;
}

/* Measuring the game's own frame rate. A game that holds FG_IDLE_SHARE of the
   display's rate alone gets no inserted frames, until it has lost
   FG_RESUME_SHARE of it for FG_RESUME_AFTER. It holds that rate surely when it
   does so with the model running. Where the model may be what slows it, the
   layer shows FG_PROBE_FRAMES real frames only and the last of them are timed
   (the first ones still carry the model's load). A probe is a visible stop, so
   it is made only while the game reaches FG_PROBE_SHARE of the display's rate,
   and one that finds the game slow doubles the wait for the next. True while
   the model is to be left out. */
#define FG_PROBE_FRAMES 24
#define FG_PROBE_SETTLE 8
#define FG_IDLE_SHARE 0.85
#define FG_RESUME_SHARE 0.75
/* A game that waits for the display falls to half its rate when it just misses
   it; the rest of the way to 0.5 is for measuring error. */
#define FG_PROBE_SHARE 0.45
#define FG_IDLE_AFTER 1.0
#define FG_RESUME_AFTER 1.0
/* The least time in either state. */
#define FG_IDLE_HOLD 3.0

static bool
fg_native_check(struct exevery_fg_policy *st, double dt, double now) {
  if (st->refresh <= 0 || st->interval <= 0)
    return st->idle_native;
  double need = st->interval * st->refresh;
  st->native_for += dt;
  if (st->idle_native) {
    st->slow_for = need * FG_RESUME_SHARE > 1 ? st->slow_for + dt : 0;
    if (st->slow_for >= FG_RESUME_AFTER && st->native_for >= FG_IDLE_HOLD) {
      st->idle_native = false;
      st->native_for = st->slow_for = 0;
      st->probe_next = now + st->probe_wait;
    }
    return st->idle_native;
  }
  if (st->probe_left > 0) {
    if (st->probe_left <= FG_PROBE_FRAMES - FG_PROBE_SETTLE && dt > 0) {
      st->probe_sum += dt;
      st->probe_n++;
    }
    if (--st->probe_left == 0) {
      double native = st->probe_n > 0 ? st->probe_sum / st->probe_n * st->refresh : 0;
      if (native > 0 && native * FG_IDLE_SHARE <= 1) {
        st->idle_native = true;
        st->native_for = st->slow_for = 0;
        st->probe_wait = FG_PROBE_EVERY;
      } else {
        st->probe_wait = fmin(st->probe_wait * 2, FG_PROBE_MOST);
      }
      st->probe_next = now + st->probe_wait;
    }
    return true;
  }
  st->quiet_for = need * FG_IDLE_SHARE <= 1 ? st->quiet_for + dt : 0;
  if (st->quiet_for >= FG_IDLE_AFTER && st->native_for >= FG_IDLE_HOLD) {
    st->idle_native = true;
    st->native_for = st->slow_for = st->quiet_for = 0;
    return true;
  }
  if (st->probe_next <= 0) {
    st->probe_next = now + 5.0; /* the first look, once the game is past its first frames */
    return false;
  }
  if (now >= st->probe_next && st->m_eff >= 2 && need * FG_PROBE_SHARE <= 1) {
    st->probe_left = FG_PROBE_FRAMES;
    st->probe_sum = 0;
    st->probe_n = 0;
    return true;
  }
  return false;
}

/* A model made smaller while the game loaded or in one heavy scene grows back
   when there is room for it: twice the pixels cost up to about twice the time. */
#define FG_ROOM_FRAMES 90
#define FG_ROOM_SHARE 0.6

static bool
fg_raise_budget(struct exevery_fg_policy *st, double cost, double now) {
  st->room = st->budget < 1 && st->interval > 0 && cost * 2 < FG_ROOM_SHARE * st->interval ? st->room + 1 : 0;
  if (st->room < FG_ROOM_FRAMES || now < st->raise_at)
    return false;
  st->budget = st->budget * 2 > 1 ? 1 : st->budget * 2;
  st->room = 0;
  st->over_hist = st->over_n = 0;
  st->raise_at = now + st->raise_wait;
  return true;
}

static enum exevery_fg_activity
fg_account(struct exevery_fg_policy *st, double cost, double now) {
  st->good_for += st->interval;
  if (st->good_for >= FG_FAIL_FORGET)
    st->fail_wait = FG_FAIL_WAIT;
  if (fg_raise_budget(st, cost, now))
    return EXEVERY_FG_KEEP;
  /* Auto inserts only where a refresh would go without a frame, and a late
     insert just leaves the real frame on screen, so it allows more. */
  bool over = cost > (st->m_user == 1 || st->filling ? 0.95 : 0.75) * st->interval;
  st->over_hist = (st->over_hist << 1 | over) & 0xffff;
  if (st->over_n < 16)
    st->over_n++;
  st->calm = cost < 0.35 * st->interval ? st->calm + 1 : 0;
  if (st->over_n >= 16 && __builtin_popcount(st->over_hist) >= 8 && st->budget > 0.3f) {
    /* Smaller frames first: the pool is rebuilt at the next frame. */
    st->budget *= 0.5f;
    st->over_hist = st->over_n = 0;
    /* A larger one was tried too soon: wait longer before the next try. */
    if (st->raise_at > 0)
      st->raise_wait = st->raise_wait * 2 > 160 ? 160 : st->raise_wait * 2;
    st->raise_at = now + st->raise_wait;
    st->room = 0;
    return EXEVERY_FG_KEEP;
  } else if (st->over_n >= 16 && __builtin_popcount(st->over_hist) >= 8) {
    /* From what ran, not from a multiple auto was not using. */
    if (st->m_user == 1 && st->m_eff > st->level)
      st->m_eff = st->level;
    st->m_eff--;
    st->over_hist = st->over_n = st->calm = 0;
    /* The larger multiple was tried again too soon: wait longer. */
    if (st->step_up_at > 0)
      st->step_wait = fmin(st->step_wait * 2, 160);
    st->step_up_at = now + st->step_wait;
    if (st->m_eff < 2) {
      st->retry_at = now + st->backoff;
      st->backoff = st->backoff * 2 > 120 ? 120 : st->backoff * 2;
      return EXEVERY_FG_PAUSED;
    }
    return EXEVERY_FG_KEEP;
  } else if (st->calm >= 240 && st->m_eff < fg_most(st) && st->m_eff >= 2 && now >= st->step_up_at) {
    st->m_eff++;
    st->calm = 0;
    return EXEVERY_FG_KEEP;
  } else if (st->calm >= 240 && st->m_eff >= 2) {
    st->backoff = st->step_wait = 10;
    st->step_up_at = 0;
    if (st->budget >= 1)
      st->raise_wait = 10;
  }
  return EXEVERY_FG_KEEP;
}

struct exevery_fg_decision
exevery_fg_decide(struct exevery_fg_policy *st, double dt, double after,
                  double now, unsigned refresh, int built_multiplier) {
  os_unfair_lock_lock(&st->lock);
  st->refresh = refresh;
  /* The rate from before a stall stands until the frames after it say more. */
  bool steady = dt > 0 && dt < FG_STALL;
  if (steady)
    st->interval = st->interval > 0 ? st->interval * 0.85 + dt * 0.15 : dt;
  if (after > 0 && st->interval > 0 && st->interval < after)
    st->interval = after;
  struct exevery_fg_decision decision = {0};
  bool hold = fg_native_check(st, steady ? dt : 0, now);
  if (steady && !st->idle_native) {
    int pool = fg_pool_multiplier(st);
    fg_follow_rate(st, dt);
    if (fg_pool_multiplier(st) != pool)
      atomic_store_explicit(st->request, fg_pool_request(st), memory_order_release);
  }
  if (st->fail_until > 0 && now >= st->fail_until) {
    st->fail_until = 0;
    if (st->m_eff >= 2)
      decision.activity = EXEVERY_FG_ACTIVE;
  }
  bool rest = hold || !steady || st->fail_until > 0;
  st->filling = false;
  if (!steady)
    st->fill_acc = 0;
  int m = rest ? 1 : fg_choose_multiplier(st, now, &decision.activity);
  bool paced = st->m_user == 1 || st->filling;
  m = m > built_multiplier ? built_multiplier : m;

  /* Preserve the model's history in auto mode even if the next refresh
     already has a real frame. */
  decision.direct_present = st->idle_native;
  decision.multiplier = m;
  decision.model_multiplier = !rest && paced && m < 2 && built_multiplier >= 2 && st->m_eff >= 2 ? 2 : m;
  decision.requested = st->m_user;
  decision.frame_interval = steady ? st->interval : 0;
  decision.display_interval = 1.0 / st->refresh;
  /* One frame a refresh, or evenly over the game's frame when that is longer
     than the frames there are. */
  int cap = paced ? st->m_eff : m;
  if (st->m_user == 1 && cap > st->level)
    cap = st->level;
  cap = cap > built_multiplier ? built_multiplier : cap;
  decision.present_interval = paced && (m < cap || st->interval * st->refresh <= cap) ? decision.display_interval
                                                                                    : st->interval / m;
  /* What the user is told: the multiple held, not the count of each frame, which
     changes from one to the next wherever a game frame is no whole number of
     refreshes. */
  int level = st->level < st->m_eff ? st->level : st->m_eff;
  decision.shown_multiplier = rest || st->m_eff < 2 ? 1 : paced ? level : m;
  if (decision.shown_multiplier > built_multiplier)
    decision.shown_multiplier = built_multiplier;
  os_unfair_lock_unlock(&st->lock);
  return decision;
}

enum exevery_fg_activity
exevery_fg_account(struct exevery_fg_policy *st, double cost, double now) {
  os_unfair_lock_lock(&st->lock);
  float budget = st->budget;
  enum exevery_fg_activity activity = fg_account(st, cost, now);
  if (st->budget != budget)
    atomic_store_explicit(st->request, fg_pool_request(st), memory_order_release);
  os_unfair_lock_unlock(&st->lock);
  return activity;
}

enum exevery_fg_activity
exevery_fg_fail(struct exevery_fg_policy *st, double now) {
  os_unfair_lock_lock(&st->lock);
  st->fail_until = now + st->fail_wait;
  st->fail_wait = fmin(st->fail_wait * 2, FG_FAIL_MOST);
  st->good_for = 0;
  st->over_hist = st->over_n = st->calm = st->room = 0;
  os_unfair_lock_unlock(&st->lock);
  return EXEVERY_FG_PAUSED;
}
