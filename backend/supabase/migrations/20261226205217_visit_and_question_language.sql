-- Each person may read a translation of the same stable question. The original
-- prompt key, answer text, attribution and couple calendar are unchanged.
alter table tw_private.people add column question_language text not null default 'en'
  check (question_language in ('en','es'));
alter table tw_private.pairs add column visit_day date;
alter table tw_private.prompts add column spanish text unique check (length(spanish) between 10 and 220);
update tw_private.prompts p set spanish=t.translation from (values
  ('paper-01', '¿Qué pequeño momento de tu día me habrías guardado?'),
  ('paper-02', '¿Qué sonido me transportaría al lugar donde estás ahora?'),
  ('paper-03', '¿Qué prepararíamos para desayunar si mañana despertáramos juntos?'),
  ('paper-04', '¿En qué momento de esta semana te sorprendiste sonriendo?'),
  ('paper-05', '¿Qué lugar cerca de casa me enseñarías primero una tarde de lluvia?'),
  ('paper-06', '¿Qué cosa cotidiana echas de menos hacer a mi lado?'),
  ('paper-07', 'Si pudieras esconder una nota en mi bolso, ¿qué diría?'),
  ('paper-08', '¿Qué viste hoy que quizá yo habría pasado por alto?'),
  ('paper-09', '¿Cuándo sientes que la distancia entre nosotros se acorta un poco?'),
  ('paper-10', '¿Cómo sería para ti un domingo perfecto sin prisas conmigo?'),
  ('paper-11', '¿Qué costumbre mía se ha convertido, sin darte cuenta, en una tuya?'),
  ('paper-12', '¿Qué pondrías en una lista de canciones para la última hora de nuestro próximo viaje?'),
  ('paper-13', '¿Qué plato de tu infancia te gustaría preparar conmigo?'),
  ('paper-14', '¿Qué pequeño logro te gustaría que celebráramos?'),
  ('paper-15', '¿Qué te ayuda a hablar de un día difícil?'),
  ('paper-16', 'Si tuviéramos una hora juntos y nada de dinero para gastar, ¿qué haríamos?'),
  ('paper-17', '¿Qué te gustaría que te preguntara más a menudo?'),
  ('paper-18', '¿Qué foto reciente convertirías en una postal para mí?'),
  ('paper-19', '¿Qué has aprendido sobre ti este mes?'),
  ('paper-20', 'Si nuestra próxima llamada fuera un pícnic, ¿qué llevarías?'),
  ('paper-21', '¿Qué gesto amable de alguien recuerdas de estos últimos días?'),
  ('paper-22', '¿Qué recuerdo de nuestros primeros días conservas con un detalle sorprendente?'),
  ('paper-23', '¿Qué sería lo primero que pondríamos en un estante de nuestra cocina?'),
  ('paper-24', '¿Qué estás deseando contarme en persona?'),
  ('paper-25', '¿Qué te hace sentir mi cariño cuando te faltan las palabras?'),
  ('paper-26', '¿Qué rincón de tu ciudad te recuerda a nosotros?'),
  ('paper-27', '¿Qué podríamos aprender juntos en diez minutos esta semana?'),
  ('paper-28', '¿Qué nombre le pondrías a un pequeño café que lleváramos juntos?'),
  ('paper-29', '¿Qué te gustaría recordar de esta etapa de nuestras vidas?'),
  ('paper-30', '¿Cuál de nuestras diferencias te ha enseñado algo valioso?'),
  ('paper-31', '¿Qué olor te transporta a un día feliz?'),
  ('paper-32', 'Si pudiera regalarte una tarde tranquila, ¿cómo la organizarías?'),
  ('paper-33', '¿Qué merece un poco más de espacio en tu semana?'),
  ('paper-34', '¿Qué fue lo más inesperado que te hizo pensar en mí hoy?'),
  ('paper-35', '¿Qué tradición te gustaría empezar en nuestra próxima visita?'),
  ('paper-36', '¿Cómo es para ti un saludo de los que se recuerdan?'),
  ('paper-37', 'Si nuestra relación tuviera un museo, ¿qué habría en la primera vitrina?'),
  ('paper-38', '¿Qué parte de tu trayecto diario o de tu paseo te gustaría enseñarme?'),
  ('paper-39', '¿Cuándo has sentido que te entendía mejor?'),
  ('paper-40', '¿Cuál de tus aficiones te gustaría enseñarme?'),
  ('paper-41', '¿Qué pequeño detalle meterías en mi maleta para hacer más cómodo mi próximo viaje largo?'),
  ('paper-42', 'Si intercambiáramos rutinas por un día, ¿qué me sorprendería más?'),
  ('paper-43', '¿Qué te gustaría que hiciéramos juntos con los teléfonos guardados?'),
  ('paper-44', '¿Dónde nos sentaríamos a ver cómo cambia de color el cielo?'),
  ('paper-45', '¿Qué frase de una conversación nuestra todavía te hace reír?'),
  ('paper-46', '¿Qué te gustaría que te preguntaran sobre tu día?'),
  ('paper-47', '¿Qué tipo de ánimo te ayuda más cuando sientes nervios?'),
  ('paper-48', '¿Qué pequeño detalle elegirías para una habitación que compartiéramos?'),
  ('paper-49', 'Si pudieras enviarme un minuto del tiempo que hizo hoy, ¿cuál elegirías?'),
  ('paper-50', '¿Para qué te alegra haber encontrado un rato esta semana?'),
  ('paper-51', '¿Qué pequeño ritual te hace sentir en casa estés donde estés?'),
  ('paper-52', '¿Qué haría un poco más llevadera nuestra próxima despedida?'),
  ('paper-53', 'Si escribiéramos un cuento infantil juntos, ¿quién sería protagonista?'),
  ('paper-54', '¿Qué te costaba antes y ahora te resulta fácil?'),
  ('paper-55', '¿Qué guardarías en una cápsula del tiempo para abrirla juntos el año que viene?'),
  ('paper-56', '¿En qué lugar te gustaría perderte un poco conmigo?'),
  ('paper-57', '¿Cómo podríamos compartir un día ajetreado sin complicarnos?'),
  ('paper-58', '¿Cuándo te apetece más tener un rato para ti?'),
  ('paper-59', '¿Qué celebración de tu familia o comunidad te encantaría compartir conmigo?'),
  ('paper-60', '¿Qué valoras de nuestra forma de resolver un malentendido?'),
  ('paper-61', '¿Cuál sería nuestro tentempié ideal a medianoche?'),
  ('paper-62', '¿Qué pequeña aventura podríamos probar cada uno antes de nuestra próxima llamada?'),
  ('paper-63', '¿Qué te gustaría que pudiera ver a través de tus ojos?'),
  ('paper-64', '¿Qué te gustaría que hiciéramos la primera mañana de nuestra próxima visita?'),
  ('paper-65', '¿Cuál de tus historias favoritas esperas que yo nunca me canse de escuchar?'),
  ('paper-66', '¿Qué tipo de sorpresa te hace sentir más a gusto?'),
  ('paper-67', 'Si pudiéramos repetir una tarde cualquiera juntos, ¿cuál elegirías?'),
  ('paper-68', '¿Qué palabra del lugar donde creciste te gustaría enseñarme?'),
  ('paper-69', '¿En qué momento del día te vendría bien que te echara una mano?'),
  ('paper-70', '¿Qué te parecería divertido intentar juntos aunque se nos diera mal?'),
  ('paper-71', '¿Qué hiciste hoy que habría llenado de orgullo a tu yo de la infancia?'),
  ('paper-72', '¿Qué detalle de nuestra relación te gustaría llevar contigo a la próxima semana?')
) as t(prompt,translation) where p.id=t.prompt;
alter table tw_private.prompts alter column spanish set not null;

-- Retain the bounded page. Search questions in the reader's language and both original answers.
create or replace function tw_private.history_list(p tw_private.pairs, u uuid, arg jsonb)
returns jsonb language sql stable set search_path = '' as $$
  with page as materialized (
    select c.day, c.prompt, fav.person is not null as saved, reader.question_language as lang
    from tw_private.days c
    join tw_private.people reader on reader.id=u
    left join tw_private.favourites fav on fav.pair=c.pair and fav.day=c.day and fav.person=u
    where u in (p.first_id,p.second_id) and p.ended_at is null
      and c.pair=p.id and c.completed_at is not null
      and c.day < coalesce(nullif(arg->>'before','')::date,'infinity'::date)
      and (coalesce(arg->>'favourites','') <> 'true' or fav.person is not null)
      and (coalesce(arg->>'query','') = '' or exists (
          select from tw_private.prompts q where q.id=c.prompt
            and strpos(lower(case when reader.question_language='es' then q.spanish else q.question end),lower(left(arg->>'query',120)))>0)
        or exists (
          select from tw_private.notes n where n.pair=p.id and n.day=c.day
            and strpos(lower(n.body),lower(left(arg->>'query',120)))>0))
    order by c.day desc limit 21
  ), letters as (
    select c.day, jsonb_build_object(
      'id',c.day,'prompt',q.id,'question',case when c.lang='es' then q.spanish else q.question end,
      'reset',tw_private.iso((c.day+1)::timestamp at time zone p.zone),
      'state','revealed',
      'mine',jsonb_build_object('text',a.body,'voice',a.has_voice,'reaction',a.reaction),
      'theirs',jsonb_build_object('text',b.body,'voice',b.has_voice,'reaction',b.reaction),
      'favourite',c.saved,'skipRequested',false,'partnerSkip',false
    ) as letter
    from (select * from page order by day desc limit 20) c
    join tw_private.prompts q on q.id=c.prompt
    join tw_private.notes a on a.pair=p.id and a.day=c.day and a.author=u
    join tw_private.notes b on b.pair=p.id and b.day=c.day
      and b.author=case when u=p.first_id then p.second_id else p.first_id end
  )
  select jsonb_strip_nulls(jsonb_build_object(
    'pairId',p.id,
    'memories',coalesce(jsonb_agg(letter order by day desc),'[]'::jsonb),
    'next',case when (select count(*) from page)>20 then min(day) end
  )) from letters
$$;
revoke all on function tw_private.history_list(tw_private.pairs,uuid,jsonb)
  from public, anon, authenticated, service_role;

-- Preserve the original, locked lifecycle as a private implementation detail.
-- The new actions call state first. That authenticates the subject, checks both
-- membership rows and holds the same profile and relationship locks until commit.
alter function tw_private.route(text,jsonb) rename to locked_action;
revoke all on function tw_private.locked_action(text,jsonb) from public,anon,authenticated,service_role;

create function tw_private.route(op text, arg jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  u uuid := auth.uid();
  result jsonb;
  k uuid;
  lang text;
  current_visit date;
  requested date;
  today date;
  translated text;
  entries jsonb;
begin
  result := tw_private.locked_action(case when op in ('language','visit') then 'state' else op end, arg);
  if result ? 'error' or result ? 'deletionRequested' or op='audio' or result ? 'memories' then
    return result;
  end if;

  if op='language' then
    if coalesce(arg->>'language','') not in ('es','en') then return '{"error":"invalid"}'; end if;
    update tw_private.people set question_language=arg->>'language' where id=u;
  end if;
  select question_language into lang from tw_private.people where id=u;

  if result ? 'entries' then
    if lang='es' then
      select coalesce(jsonb_agg(jsonb_set(entry,'{question}',to_jsonb(coalesce(q.spanish,entry->>'question')))
              order by ord),'[]'::jsonb) into entries
        from jsonb_array_elements(result->'entries') with ordinality e(entry,ord)
        left join tw_private.prompts q on q.question=entry->>'question';
      result := jsonb_set(result,'{entries}',entries);
    end if;
    return result;
  end if;

  k := (result#>>'{pair,id}')::uuid;
  if k is not null then
    select visit_day into current_visit from tw_private.pairs where id=k and ended_at is null;
  end if;
  if op='visit' then
    if k is null or k::text is distinct from arg->>'pair' then return '{"error":"pair_changed"}'; end if;
    if jsonb_typeof(arg->'visit') is distinct from 'string' or
       jsonb_typeof(arg->'expected') is distinct from 'string' then return '{"error":"invalid"}'; end if;
    if arg->>'visit' <> '' then
      if arg->>'visit' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then return '{"error":"visit_date"}'; end if;
      requested := (arg->>'visit')::date;
      today := (result#>>'{today,id}')::date;
      if requested < today then return '{"error":"visit_date"}'; end if;
    end if;
    if coalesce(current_visit::text,'') <> arg->>'expected' and requested is distinct from current_visit then
      return '{"error":"visit_changed"}';
    end if;
    update tw_private.pairs set visit_day=requested where id=k;
    current_visit := requested;
  end if;

  if current_visit is not null then
    result := jsonb_set(result,'{pair,visit}',to_jsonb(current_visit));
  end if;
  if lang='es' then
    result := jsonb_set(result,'{me,language}',to_jsonb(lang));
    if k is not null then
      select spanish into translated from tw_private.prompts where id=result#>>'{today,prompt}';
      result := jsonb_set(result,'{today,question}',to_jsonb(translated));
    end if;
  end if;
  return result;
exception when invalid_datetime_format or datetime_field_overflow then
  return '{"error":"visit_date"}';
end $$;
revoke all on function tw_private.route(text,jsonb) from public,anon,authenticated,service_role;
grant execute on function tw_private.route(text,jsonb) to authenticated;
create or replace function public.together_v1(op text, arg jsonb default '{}'::jsonb)
returns jsonb language sql security invoker set search_path='' as $$
  select tw_private.route(op,arg)
$$;
revoke all on function public.together_v1(text,jsonb) from public,anon,service_role;
grant execute on function public.together_v1(text,jsonb) to authenticated;
