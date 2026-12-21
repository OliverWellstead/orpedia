#ifndef CAL_CORE_H
#define CAL_CORE_H

// C ABI for the Rust calendar engine (core/src/api.rs).
// Every returned `char *` is owned by the caller and must be released with
// cal_free(). Payloads are UTF-8 JSON.

#include <stdint.h>

typedef struct {
    const char *uid;
    int64_t start_day;
    int32_t start_min;
    int64_t end_day;
    int32_t end_min;
    int32_t kind;
    int32_t color;
    const char *rrule;
    const char *title;
    const char *notes;
    const char *location;
} CalEventInput;

typedef struct {
    const char *id;
    int32_t day;
    int32_t period;
    int32_t week;
    int32_t color;
    const char *title;
    const char *teacher;
    const char *room;
} CalCourseInput;

char *cal_init(const char *dir);
char *cal_state(void);
char *cal_day(int64_t day);
char *cal_range(int64_t from, int64_t to);
char *cal_month_grid(int64_t year, int64_t month);
char *cal_now(int64_t day, int32_t minute);
char *cal_add_event(const CalEventInput *event);
char *cal_delete_event(const char *uid);
char *cal_add_course(const CalCourseInput *course);
char *cal_delete_course(const char *id);
char *cal_set_school(int32_t cycle_weeks, int64_t term_start, const char *periods_tsv);
char *cal_perf(void);
char *cal_today_hint(void);
void cal_free(char *payload);

#endif /* CAL_CORE_H */
