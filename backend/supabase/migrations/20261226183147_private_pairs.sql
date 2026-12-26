-- Additive v1 schema. No references to historical application tables or buckets.
create schema tw_private;
revoke all on schema tw_private from public, anon, authenticated;
alter default privileges in schema tw_private revoke execute on functions from public;

create table tw_private.people (
    id uuid primary key references auth.users(id) on delete cascade,
    name text not null default '' check (char_length(name) <= 48),
    zone text not null default 'UTC',
    created_at timestamptz not null default now()
);

create table tw_private.invitations (
    owner_id uuid primary key references tw_private.people on delete cascade,
    code_hash bytea unique not null,
    expires_at timestamptz not null
);
create table tw_private.attempts (
    actor uuid references tw_private.people on delete cascade,
    purpose text not null check (purpose in ('invite','join')),
    start_at timestamptz not null,
    attempts integer not null,
    primary key (actor, purpose)
);

-- A pair is one particular relationship epoch. Reconnecting allocates a new key.
create table tw_private.pairs (
    id uuid primary key default gen_random_uuid(),
    first_id uuid not null references tw_private.people on delete cascade,
    second_id uuid not null references tw_private.people on delete cascade,
    zone text not null,
    since timestamptz not null default now(),
    ended_at timestamptz,
    check (first_id <> second_id)
);
create index pairs_first on tw_private.pairs(first_id);
create index pairs_second on tw_private.pairs(second_id);
create table tw_private.members (
    person uuid primary key references tw_private.people on delete cascade,
    pair uuid not null references tw_private.pairs on delete cascade
);
create index members_pair on tw_private.members(pair);

create table tw_private.prompts (
    id text primary key,
    ordinal integer unique not null check (ordinal >= 0),
    question text unique not null check (length(question) between 10 and 220)
);
insert into tw_private.prompts (id, ordinal, question) values
    ('paper-01', 0, 'What small part of your day would you have saved for me?'),
    ('paper-02', 1, 'Which sound would bring me straight into the room with you?'),
    ('paper-03', 2, 'What would we make for breakfast if we woke up together tomorrow?'),
    ('paper-04', 3, 'When did you catch yourself smiling this week?'),
    ('paper-05', 4, 'Which place near home would you show me first on a rainy afternoon?'),
    ('paper-06', 5, 'What ordinary thing do you miss doing side by side?'),
    ('paper-07', 6, 'If you could tuck a note into my bag, what would it say?'),
    ('paper-08', 7, 'What did you notice today that I might have walked right past?'),
    ('paper-09', 8, 'When does the distance between us feel a little smaller?'),
    ('paper-10', 9, 'What would your perfect slow Sunday with me look like?'),
    ('paper-11', 10, 'Which habit of mine has quietly become one of yours?'),
    ('paper-12', 11, 'What would you put on a playlist for the last hour of our next trip?'),
    ('paper-13', 12, 'Which meal from childhood would you like to cook for me?'),
    ('paper-14', 13, 'What''s a tiny win you''d like us to celebrate?'),
    ('paper-15', 14, 'What makes a hard day easier to talk about?'),
    ('paper-16', 15, 'If we had an hour together and no money to spend, where would we go?'),
    ('paper-17', 16, 'What would you like me to ask you more often?'),
    ('paper-18', 17, 'Which recent photo would you turn into a postcard for me?'),
    ('paper-19', 18, 'What''s one thing you learned about yourself this month?'),
    ('paper-20', 19, 'If our next call were a picnic, what would you bring?'),
    ('paper-21', 20, 'What did someone do for you recently that felt especially kind?'),
    ('paper-22', 21, 'Which moment from our early days do you remember in surprising detail?'),
    ('paper-23', 22, 'What would be the first thing on our shared kitchen shelf?'),
    ('paper-24', 23, 'What''s something you''re looking forward to telling me in person?'),
    ('paper-25', 24, 'What helps you feel cared for when you''re low on words?'),
    ('paper-26', 25, 'Which corner of your city reminds you of us?'),
    ('paper-27', 26, 'What could we learn together in ten minutes a week?'),
    ('paper-28', 27, 'What would you name a little café we ran together?'),
    ('paper-29', 28, 'What would you like to remember about this season of our lives?'),
    ('paper-30', 29, 'Which of our differences has taught you something useful?'),
    ('paper-31', 30, 'What smell takes you back to a good day?'),
    ('paper-32', 31, 'If you could give me a quiet afternoon, how would you plan it?'),
    ('paper-33', 32, 'What deserves a little more room in your week?'),
    ('paper-34', 33, 'What''s the most unexpected thing that made you think of me today?'),
    ('paper-35', 34, 'Which tradition would you like us to start on our next visit?'),
    ('paper-36', 35, 'What does a really good hello look like to you?'),
    ('paper-37', 36, 'If our relationship had a museum, what would be in the first display?'),
    ('paper-38', 37, 'Which part of your commute or daily walk should I see?'),
    ('paper-39', 38, 'When did you feel most understood by me?'),
    ('paper-40', 39, 'Which of your interests would you like to teach me about?'),
    ('paper-41', 40, 'What small comfort would you pack for my next long journey?'),
    ('paper-42', 41, 'If we traded routines for a day, what would surprise me most?'),
    ('paper-43', 42, 'What would you like to do together with our phones put away?'),
    ('paper-44', 43, 'Where would we sit to watch the sky change colour?'),
    ('paper-45', 44, 'What line from one of our conversations still makes you laugh?'),
    ('paper-46', 45, 'What''s a question you wish people asked you about your day?'),
    ('paper-47', 46, 'What kind of encouragement feels best when you''re nervous?'),
    ('paper-48', 47, 'Which tiny detail would you choose for a room we shared?'),
    ('paper-49', 48, 'If you could send me a minute of today''s weather, when would you choose?'),
    ('paper-50', 49, 'What did you make time for this week that you''re glad you did?'),
    ('paper-51', 50, 'Which little ritual helps you feel at home wherever you are?'),
    ('paper-52', 51, 'What would make saying goodbye a little gentler next time?'),
    ('paper-53', 52, 'If we wrote a children''s book together, who would be the hero?'),
    ('paper-54', 53, 'What''s something you used to find difficult that comes easily now?'),
    ('paper-55', 54, 'What would you put in a time capsule for us to open next year?'),
    ('paper-56', 55, 'Which place would you happily get a little lost in with me?'),
    ('paper-57', 56, 'What''s an easy way we could make a busy day feel shared?'),
    ('paper-58', 57, 'When do you most like to have a little time to yourself?'),
    ('paper-59', 58, 'Which family or community celebration would you love to share with me?'),
    ('paper-60', 59, 'What do you appreciate about the way we work through a misunderstanding?'),
    ('paper-61', 60, 'What would our ideal midnight snack be?'),
    ('paper-62', 61, 'Which small adventure could we each try before our next call?'),
    ('paper-63', 62, 'What''s something you wish I could see through your eyes?'),
    ('paper-64', 63, 'What would you like us to do on the first morning of our next visit?'),
    ('paper-65', 64, 'Which of your favourite stories do you hope I never tire of hearing?'),
    ('paper-66', 65, 'What kind of surprise makes you feel most at ease?'),
    ('paper-67', 66, 'If we could replay one ordinary evening, which one would you choose?'),
    ('paper-68', 67, 'What''s a word from home you''d like to teach me?'),
    ('paper-69', 68, 'Which part of your day could use an extra pair of hands?'),
    ('paper-70', 69, 'What sounds like fun to try together even if we''re both bad at it?'),
    ('paper-71', 70, 'What did you do today that your younger self would be proud of?'),
    ('paper-72', 71, 'What is one thing about us you want to carry into next week?');

create table tw_private.days (
    pair uuid not null references tw_private.pairs on delete cascade,
    day date not null,
    prompt text not null references tw_private.prompts,
    skip_one boolean not null default false,
    skip_two boolean not null default false,
    completed_at timestamptz,
    primary key (pair, day),
    check (completed_at is null or not (skip_one or skip_two))
);
create index completed_days on tw_private.days (pair, day desc) where completed_at is not null;
create table tw_private.notes (
    pair uuid not null,
    day date not null,
    author uuid not null references tw_private.people on delete cascade,
    body text not null check (char_length(body) <= 1500),
    has_voice boolean not null,
    reaction text check (reaction in ('heart','talk','smile')),
    primary key (pair, day, author),
    foreign key (pair, day) references tw_private.days on delete cascade,
    check (char_length(btrim(body)) > 0 or has_voice)
);
create table tw_private.favourites (
    pair uuid not null,
    day date not null,
    person uuid not null references tw_private.people on delete cascade,
    primary key (pair, day, person),
    foreign key (pair, day) references tw_private.days on delete cascade
);
create index my_favourites on tw_private.favourites (pair, person, day desc);
-- An authenticated, transaction-local store for small clips. No shareable URL.
create table tw_private.clips (
    pair uuid not null,
    day date not null,
    author uuid not null,
    bytes bytea not null check (octet_length(bytes) between 16 and 524288),
    primary key (pair, day, author),
    foreign key (pair, day, author) references tw_private.notes on delete cascade
);
create table tw_private.deletion_requests (
    person uuid primary key references auth.users on delete cascade,
    requested_at timestamptz not null default now()
);

do $$
declare t text;
begin
    for t in select tablename from pg_tables where schemaname='tw_private' loop
        execute format('alter table tw_private.%I enable row level security', t);
    end loop;
end $$;
revoke all on all tables in schema tw_private from public, anon, authenticated, service_role;
revoke all on all functions in schema tw_private from public, anon, authenticated, service_role;
