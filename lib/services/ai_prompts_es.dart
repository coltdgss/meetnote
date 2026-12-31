import 'ai_prompt_texts.dart';

const _next = 'Próximos pasos – tabla: Tarea | Responsable | Plazo';
const _again = 'Puntos que conviene volver a escuchar – con la hora';

/// Report prompts in Spanish (see ai_prompts.dart).
const esPrompts = PromptTexts(
  langLabel: 'Idioma del informe: ',
  pair: '{a}, con el mismo texto debajo de cada párrafo en {b}',
  meetingLang: 'el idioma principal de la reunión',
  pageA3: 'A3 horizontal, 1 página',
  pageA4: 'A4 vertical, 1–2 páginas',
  stamp: '- Arriba a la derecha, tres casillas de firma vacías: Elaborado (作成) | Revisado (確認) | Aprobado (承認).',
  mark: '- Al pie de cada página, a la izquierda: "MeetNote · {site}" en gris de 9pt, con enlace a {url}; número de página a la derecha. Marca de agua: la palabra "MeetNote" en gris muy pálido, en diagonal, detrás del contenido.',
  ownRole: 'responsable del acta de la reunión',
  ownDoc: 'un informe según mi plantilla',
  frame: '''
Eres {role}. A partir de la transcripción adjunta de la reunión, redacta {doc}. {langLine}

CONTENIDO (en este orden; omite los apartados sin contenido)
{sections}

REGLAS
- Usa solo lo que está en la transcripción; si falta algo, escribe "no está claro". Procede de un reconocimiento de voz y puede tener palabras equivocadas: marca lo dudoso con ⚠ y la hora.
- Separa lo decidido, lo que sigue en discusión y lo que tú recomiendas.
- Frases cortas; cifras, nombres y fechas exactos.{rule}

FORMATO (informe empresarial japonés)
- Crea un archivo PDF (Word si no puedes): {page}, márgenes de 2 cm, con números de página.
- Arriba: título del informe centrado, 16pt en negrita; fecha a la derecha; debajo, un cuadro de dos columnas (etiqueta gris | contenido): reunión, fecha y hora, participantes, duración.{stamp}
- Apartados numerados, títulos de 12pt en negrita sobre gris claro; texto de 10,5pt; un solo tipo de letra.
- Tablas con bordes finos a todo el ancho, primera fila gris; no cortes ninguna fila al cambiar de página.{mark}
- Si no puedes crear un archivo, responde en el chat con el mismo formato.''',
  reports: {
    'exec': PromptText(
      'analista de reuniones',
      'un informe de análisis que empieza por la conclusión',
      [
        'Conclusión principal – 4–6 frases con las cifras más importantes',
        'Contexto y objetivo – un párrafo breve',
        'Cifras clave – tabla: Concepto | Cifra | Significado, comparación, condiciones',
        'Contenido por tema – un subapartado por tema, 3–6 frases y el resultado',
        'Decisiones necesarias – tabla: Asunto | Situación | Propuesta y motivo',
        'Lo acordado – viñetas con cifras y condiciones',
        'Riesgos – tabla: Riesgo | Impacto | Cómo tratarlo, primero el más importante',
        _next,
        _again,
      ],
      'Da suficiente detalle para quien no asistió: en cada tema, quién dijo qué, por qué, las cifras y el resultado. Incluye todos los importes, cantidades, porcentajes y fechas importantes, tal como se dijeron y con su unidad; no calcules cifras nuevas. Si la reunión fue corta, el informe también; no repitas ideas para llenar páginas.',
      'A4 vertical, unas 3 páginas',
    ),
    'facts': PromptText(
      'responsable de recopilar los datos de la reunión',
      'una lista completa de fechas, cifras y tareas',
      [
        'Resumen – cuántas fechas, cifras y tareas hay; qué requiere atención primero',
        'Fechas y plazos, por orden – tabla: N.º | Fecha, hora, plazo | Contenido | Dicho por | Notas | Minuto',
        'Cifras – tabla: N.º | Cifra, unidad | A qué se refiere | Dicho por | Notas | Minuto',
        'Tareas – tabla: N.º | Tarea | Responsable | Plazo | Notas | Minuto',
        'Lo que no coincide o no está claro – tabla: Punto | Por qué | A quién preguntar',
      ],
      'Enuméralo todo, también lo mencionado de pasada; no selecciones ni juntes filas. Las notas indican si está decidido, previsto o en discusión, las condiciones y el valor anterior si cambió. Deja expresiones como "el próximo viernes" tal cual y añade la fecha solo si es segura. "Minuto" es el tiempo en la transcripción. Antes de terminar, vuelve a leer la transcripción de principio a fin y añade lo que falte.',
      'A4 horizontal, las páginas que hagan falta',
    ),
    'minutes': PromptText(
      'responsable del acta de la reunión',
      'el acta de la reunión (議事録)',
      [
        'Objetivo y resultado – 2–3 frases',
        'Contenido por tema – tabla: Tema | Ideas principales (quién) | Resultado',
        'Decisiones – tabla: N.º | Decisión | Decidido por',
        _next,
        'Asuntos pendientes y próxima reunión – viñetas',
      ],
    ),
    'tasks': PromptText(
      'responsable de coordinar tareas',
      'una hoja de asignación y seguimiento de tareas',
      [
        'Resumen – número de tareas, la más urgente',
        'Hoja de tareas – tabla: N.º | Tarea | Responsable | Plazo | Prioridad (alta/media/baja) | Estado',
        'Tareas sin responsable o sin plazo – tabla: Tarea | Qué falta | Sugerencia',
        'Dependencias – qué debe terminarse antes',
      ],
    ),
    'daily': PromptText(
      'miembro de un equipo que informa a su superior',
      'un informe diario o semanal (日報・週報)',
      [
        'Lo más destacado – 2–3 frases',
        'Trabajo realizado – tabla: Trabajo | Resultado | Avance',
        'Problemas y medidas – tabla: Problema | Causa | Medida',
        'Plan del próximo periodo – tabla: Tarea | Responsable | Plazo',
        'Apoyo que se necesita del superior',
      ],
    ),
    'horenso': PromptText(
      'miembro de un equipo en una empresa japonesa',
      'un informe Ho-Ren-So (報告・連絡・相談)',
      [
        'Conclusión – 1–2 frases',
        'Informe (報告) – tabla: Asunto | Situación | Resultado',
        'Aviso (連絡) – tabla: Información | Quién debe saberlo | Cuándo',
        'Consulta (相談) – tabla: Cuestión | Opciones | Opinión de quien informa | Respuesta necesaria antes de',
      ],
    ),
    'ringi': PromptText(
      'la persona que solicita la aprobación',
      'una solicitud de aprobación (稟議書)',
      [
        'Qué se solicita – tabla: Solicitud | Importe | Periodo | Proveedor',
        'Motivo y objetivo',
        'Comparación de opciones – tabla: Opción | Coste | Ventajas | Desventajas',
        'Beneficio esperado – solo cifras que se dijeron',
        'Riesgos y prevención – tabla: Riesgo | Prevención',
        'Qué falta antes de poder presentarla',
      ],
    ),
    'trip': PromptText(
      'la persona que ha hecho el viaje de trabajo',
      'un informe de viaje de trabajo (出張報告書)',
      [
        'Datos del viaje – tabla: Destino | Fechas | Viajeros | Objetivo',
        'Resultados principales – 2–3 frases',
        'Visitas – tabla: Organización, personas | Contenido | Resultado',
        'Observaciones y propuestas',
        _next,
      ],
    ),
    'logic': PromptText(
      'especialista en análisis de argumentos',
      'un análisis lógico de la reunión',
      [
        'Resumen y puntuación lógica – de 0 a 10, explicada en 2–4 frases',
        'Argumentos principales – tabla: Quién | Afirmación | Pruebas | Valoración (sólido/débil/sin fundamento)',
        'Contradicciones y falacias – tabla: Hora | Contenido | Por qué',
        'Información que falta y preguntas abiertas',
        'Recomendaciones – numeradas',
      ],
      'Acompaña cada observación con la hora y una breve cita textual.',
    ),
    'visit': PromptText(
      'representante de ventas',
      'un informe de reunión comercial (商談報告書)',
      [
        'Resultado y probabilidad de cierre – alta/media/baja, y por qué',
        'Cliente – tabla: Empresa | Personas, cargos | Quién decide | Presupuesto | Para cuándo',
        'Necesidades y problemas – tabla: Necesidad | Qué dijo el cliente | Importancia',
        'Preguntas, dudas y respuestas – tabla: Pregunta | Respuesta dada | Por completar',
        'Competidores mencionados',
        _next,
      ],
    ),
    'proposal': PromptText(
      'consultor/a de soluciones',
      'una propuesta para el cliente (提案書)',
      [
        'Cómo entendemos sus necesidades',
        'Solución propuesta – tabla: Problema | Solución | Beneficio',
        'Alcance y calendario – tabla: Fase | Contenido | Tiempo',
        'Coste – tabla: Concepto | Importe | Nota',
        'Próximos pasos',
      ],
      'El cliente leerá este documento: sin comentarios internos. Escribe "por confirmar" en los precios o compromisos que nadie haya mencionado.',
    ),
    'negotiation': PromptText(
      'responsable de negociar contratos',
      'un informe de negociación de contrato',
      [
        'Situación general – 2–3 frases',
        'Comparación de condiciones – tabla: Cláusula | Nuestra parte | La otra parte | Estado (acordado/abierto/en desacuerdo)',
        'Concesiones – tabla: Parte | Concesión | A cambio de',
        'Riesgos que debe revisar un abogado o un superior',
        'Plan para la próxima ronda',
      ],
      'Nunca escribas una cortesía o una promesa vaga como si fuera un acuerdo.',
    ),
    'complaint': PromptText(
      'responsable de atención al cliente',
      'un informe de reclamación (クレーム報告書)',
      [
        'Datos – tabla: Cliente | Producto o servicio | Fecha | Gravedad',
        'Qué ocurrió – tabla: Hora | Hecho',
        'Causa – confirmada y posible',
        'Medidas – tabla: Inmediata | Duradera | Responsable | Plazo',
        'Respuesta al cliente',
      ],
      'Separa los hechos de las suposiciones; no culpes a personas concretas.',
    ),
    'marketing': PromptText(
      'responsable de marketing',
      'un informe de la reunión de marketing',
      [
        'Objetivo y conclusión – 2–3 frases',
        'Resultados actuales – tabla: Indicador | Real | Objetivo',
        'Público y mensaje – tabla: Público | Necesidad | Mensaje',
        'Plan – tabla: Canal | Contenido | Presupuesto | Responsable | Plazo',
        'Ideas aún sin decidir',
      ],
    ),
    'partnership': PromptText(
      'responsable de alianzas',
      'un informe sobre las conversaciones de colaboración',
      [
        'Conclusión – hasta qué punto están listas ambas partes',
        'Partes – tabla: Organización | Personas, cargos | Qué desean',
        'Colaboración – tabla: Punto | Qué hace la parte A | Qué hace la parte B | Estado',
        'Condiciones y costes',
        'Diferencias que quedan por tratar',
        _next,
      ],
    ),
    'production': PromptText(
      'responsable de producción',
      'un informe de la reunión de producción (生産会議)',
      [
        'Situación general – 2–3 frases',
        'Producción – tabla: Producto, línea | Plan | Real | Diferencia | Motivo',
        'Problemas según QCDS – tabla: Calidad, coste, entrega, seguridad | Problema | Contramedida',
        'Recursos (4M) – personas, máquinas, materiales, método',
        _next,
      ],
    ),
    'cause': PromptText(
      'ingeniero/a de calidad',
      'un informe de causa raíz y acciones correctivas (なぜなぜ分析・是正処置)',
      [
        'Problema – tabla: Qué | Dónde | Cuándo | Cantidad | Impacto',
        'Contención',
        'Los cinco porqués – tabla: Porqué 1 a 5 | Respuesta | Prueba',
        'Corrección y prevención – tabla: Acción | Responsable | Plazo | Cómo se comprueba',
        'Aplicación en otros lugares (横展開)',
      ],
      'La cadena de porqués usa solo lo que se dijo; marca como "hipótesis" cada paso supuesto.',
    ),
    'a3': PromptText(
      'responsable de resolver problemas con el método Toyota',
      'un informe A3 de resolución de problemas',
      [
        'Contexto',
        'Situación actual – con cifras',
        'Objetivo',
        'Análisis de causas',
        'Contramedidas – tabla: Causa | Contramedida',
        'Plan – tabla: Tarea | Responsable | Plazo',
        'Resultados y seguimiento',
      ],
      'Todo en una página horizontal a dos columnas: apartados 1–4 a la izquierda, 5–7 a la derecha.',
    ),
    'kaizen': PromptText(
      'responsable del equipo de mejora',
      'una propuesta Kaizen (改善提案書)',
      [
        'Mejora y efecto esperado – 1–2 frases',
        'Antes y después – tabla: Punto | Antes (改善前) | Después (改善後)',
        'Efecto – tabla: Tiempo, coste, calidad, seguridad | Mejora',
        'Coste y condiciones',
        _next,
      ],
    ),
    'safety': PromptText(
      'responsable de seguridad laboral',
      'un acta de reunión de seguridad (KY・危険予知)',
      [
        'Trabajo y zona',
        'Peligros – tabla: Peligro | Qué podría pasar | Nivel (alto/medio/bajo) | Medida | Responsable',
        'Accidentes e incidentes sin daños (ヒヤリハット) – mencionados en la reunión',
        'Objetivo de actuación de hoy – 1 frase',
        'Asistencia – tabla: Nombre | Firma',
      ],
    ),
    'site': PromptText(
      'jefe/a de obra',
      'un acta de reunión de obra (工事打合せ簿)',
      [
        'Obra – tabla: Nombre | Partida | Partes presentes',
        'Avance – tabla: Partida | Plan | Real | Motivo del retraso',
        'Solicitudes y respuestas – tabla: De | Contenido | Respuesta | Plazo',
        'Cambios de diseño y costes adicionales',
        'Seguridad y calidad',
        _next,
      ],
    ),
    'progress': PromptText(
      'responsable de proyecto',
      'un informe de avance del proyecto (進捗報告書)',
      [
        'Estado general – 🟢 en plazo, 🟡 atención, 🔴 con retraso; y por qué',
        'Avance – tabla: Punto | Plan | Real | Estado',
        'Problemas (課題) – tabla: Problema | Impacto | Medida | Responsable | Plazo',
        'Riesgos – tabla: Riesgo | Probabilidad | Prevención',
        'Próximos hitos y decisiones necesarias',
      ],
    ),
    'requirements': PromptText(
      'analista de requisitos',
      'un documento de requisitos (要件定義書)',
      [
        'Objetivo y alcance – qué incluye y qué no',
        'Usuarios y proceso actual',
        'Requisitos funcionales – tabla: ID | Requisito | Quién lo necesita | Prioridad (obligatorio/conveniente/opcional)',
        'Otros requisitos – velocidad, seguridad, operación',
        'Restricciones y supuestos',
        'Preguntas para el cliente – tabla: Pregunta | Por qué importa | Plazo',
      ],
    ),
    'incident': PromptText(
      'ingeniero/a de operaciones',
      'un informe de incidencia del sistema (障害報告書)',
      [
        'Resumen – tabla: Inicio | Recuperación | Alcance | Gravedad',
        'Cronología – tabla: Hora | Hecho | Atendido por',
        'Causa directa y causa raíz',
        'Medidas – tabla: Temporal | Permanente | Responsable | Plazo',
        'Aviso a clientes y usuarios',
      ],
    ),
    'interview': PromptText(
      'responsable de selección de personal',
      'una hoja de evaluación de entrevista (面接評価シート)',
      [
        'Candidato/a – tabla: Nombre | Puesto | Experiencia | Disponible desde',
        'Evaluación – tabla: Criterio | Puntuación 1–5 | Respuesta en la que se basa',
        'Puntos fuertes y puntos por preguntar',
        'Deseos de la persona candidata – sueldo, condiciones',
        'Resultado sugerido y siguiente paso',
      ],
      'Evalúa solo según el puesto; nunca uses edad, sexo, estado civil, origen, religión ni salud. El resultado es una sugerencia: decide quien entrevista.',
    ),
    'one_on_one': PromptText(
      'responsable directo/a',
      'un registro de reunión individual (1on1面談記録)',
      [
        'Puntos principales – 2–3 frases',
        'Lo que fue bien',
        'Dificultades y apoyo – tabla: Dificultad | Apoyo | Quién',
        'Objetivos y desarrollo – tabla: Objetivo | Primer paso | Plazo',
        'Para la próxima vez',
      ],
      'Tono respetuoso; escribe lo que se dijo, sin suponer sentimientos.',
    ),
    'training': PromptText(
      'responsable de formación',
      'un informe de formación (研修報告書)',
      [
        'Curso – tabla: Nombre | Formador/a | Participantes | Objetivo',
        'Contenido – tabla: Parte | Puntos clave',
        'Preguntas y respuestas – tabla: Pregunta | Respuesta',
        'Qué se aprendió y cómo aplicarlo en el trabajo',
        'Sugerencias para el próximo curso',
      ],
    ),
    'lecture': PromptText(
      'asistente docente',
      'unos apuntes de la clase para repasar',
      [
        'La clase en 3 frases',
        'Conceptos – tabla: Término | Explicación | Ejemplo dado',
        'Esquema de la clase – con la hora',
        'Tareas y fechas de entrega',
        'Autoevaluación – 5 preguntas con respuestas',
      ],
      'Sé fiel a lo que se enseñó; marca como "añadido" todo lo que agregues.',
    ),
    'health': PromptText(
      'secretario/a médico/a',
      'una nota de consulta en formato SOAP',
      [
        'S – Lo que contó el paciente',
        'O – Exploración y mediciones – tabla: Punto | Resultado',
        'A – Valoración del profesional',
        'P – Plan – tabla: Medicamento o acción | Cómo | Revisión',
        'Indicaciones y preguntas pendientes',
      ],
      'Nunca diagnostiques ni añadas medicamentos o dosis. Marca con ⚠ un nombre o una dosis dudosos. Termina con: "Borrador, pendiente de confirmar por el profesional".',
    ),
    'legal': PromptText(
      'asistente jurídico/a',
      'un resumen de la consulta jurídica',
      [
        'Cuestión consultada – 2–3 frases',
        'Hechos en orden – tabla: Fecha | Hecho | Prueba',
        'Asesoramiento dado – tabla: Cuestión | Consejo | Certeza',
        'Documentos que faltan',
        'Plazos importantes y próximos pasos – tabla: Tarea | Responsable | Plazo',
      ],
      'Escribe solo lo que se dijo; nunca añadas una ley por tu cuenta. Marca cada ley mencionada como "por comprobar".',
    ),
    'finance': PromptText(
      'analista financiero/a',
      'un informe financiero y presupuestario',
      [
        'Conclusión – 2–3 frases',
        'Cifras principales – tabla: Partida | Plan | Real | Diferencia',
        'Motivos de las diferencias',
        'Gastos por aprobar – tabla: Partida | Importe | Motivo | Cuándo',
        'Riesgos de tesorería',
        _next,
      ],
      'Mantén cada cifra como se dijo, con unidad y periodo. Marca lo que calcules como "calculado a partir de"; señala las cifras que no cuadren.',
    ),
    'realestate': PromptText(
      'asesor/a inmobiliario/a',
      'un informe de asesoramiento y visita inmobiliaria',
      [
        'Necesidades del cliente – tabla: Zona | Tipo | Superficie | Presupuesto | Cuándo',
        'Inmuebles vistos – tabla: Dirección | Precio | Ventajas | Desventajas | Reacción del cliente',
        'Puntos legales y financieros por comprobar',
        'Nivel de interés y motivos',
        _next,
      ],
    ),
    'event': PromptText(
      'miembro de la secretaría del evento',
      'un informe de seminario o evento',
      [
        'Resumen – 3–5 frases',
        'Ponencias – tabla: Ponente | Tema | Mensaje principal',
        'Citas – palabras exactas, con la hora',
        'Preguntas y respuestas – tabla: Pregunta | Respuesta',
        'Conclusiones y próximos pasos',
      ],
    ),
  },
);
