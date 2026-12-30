# API local v1 para la interfaz
Proceso sin privilegios, sin red ni acceso a sensores. Desde la raíz, abrir python3 -I backend/api.py con tuberías, sin shell. Enviar un objeto JSON UTF-8 por línea y leer una línea por solicitud en orden. Cerrar stdin para terminar. También se puede importar backend.api.respond en Python.

    {"op":"snapshot","scenario":"load"}

Escenarios deterministas idle (predeterminado, GPU suspendida), load, hot (alerta thermal), lost (missing_sensor). Respuestas completas en shared/simulaciones.jsonl. Cada una lleva version 1, simulation true y hardware_write false. Rechazar versiones o banderas inesperadas. Mostrar siempre SIMULACIÓN. Las cifras son ficticias y no fijan umbrales ni predicen la respuesta del equipo.

temperatures_c contiene °C por origen. dgpu distingue active y suspended. fans se identifica por role, rpm es la velocidad simulada y boost_raw el refuerzo entero 0–255. null significa dato ausente, nunca cero. alert nulo indica ausencia de alerta simulada. profile representa el perfil de plataforma simulado y profiles las opciones ilustrativas. Los perfiles de usuario y las curvas son borradores del frontend. No existe operación de aplicar. El campo error sustituye los datos con unsupported_request (incluye JSON inválido y campos extra) o invalid_scenario. Ante error, EOF o espera superior a 2 s marcar datos indisponibles y conservar controles físicos bloqueados.
