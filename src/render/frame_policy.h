/* Copyright 2026 Exevery */
#ifndef EXEVERY_FRAME_POLICY_H
#define EXEVERY_FRAME_POLICY_H

#include "exevery_render_abi.h"

struct exevery_fg_policy *exevery_fg_create(int requested, _Atomic(struct exevery_fg_request) *);
void exevery_fg_destroy(struct exevery_fg_policy *);
void exevery_fg_set_multiplier(struct exevery_fg_policy *, int requested);
struct exevery_fg_decision exevery_fg_decide(struct exevery_fg_policy *, double dt, double after,
                                             double now, unsigned refresh, int built_multiplier);
enum exevery_fg_activity exevery_fg_account(struct exevery_fg_policy *, double cost, double now);
/* An interpolation failed or did not come back: none for a while. */
enum exevery_fg_activity exevery_fg_fail(struct exevery_fg_policy *, double now);
float exevery_fg_request_budget(struct exevery_fg_request);

#endif
