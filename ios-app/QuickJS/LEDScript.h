// Pont minimal entre Swift et QuickJS-ng 0.18.0. Aucun JSValue ne sort d'ici : sa forme change selon la puce de la montre.
#ifndef LEDScript_h
#define LEDScript_h
#include <stdbool.h>
#include <stddef.h>

typedef struct LEDScript LEDScript;
typedef void (*LEDScriptLog)(void *_Nullable info, const char *_Nonnull text);

/// Contexte isolé : `host.log` est son seul lien avec l'app. NULL si la mémoire manque.
LEDScript *_Nullable led_script_new(LEDScriptLog _Nonnull log, void *_Nullable info);
void led_script_free(LEDScript *_Nullable script);

/// Exécute `source` pendant `seconds` au plus. Le texte renvoyé est à libérer par `free` ; NULL si la mémoire manque.
/// En cas d'échec : nom de l'erreur, pile sur une seule ligne, puis message, séparés par des retours à la ligne.
char *_Nullable led_script_eval(LEDScript *_Nonnull script, const char *_Nonnull source, size_t length,
                                const char *_Nonnull file, double seconds, bool *_Nonnull failed);

#endif
