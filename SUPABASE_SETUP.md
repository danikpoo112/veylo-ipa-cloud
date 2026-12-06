# VEYLO IPA CLOUD: подключение Supabase

Эта версия интерфейса использует Supabase Auth и приватный Storage bucket.

## 1. Создать проект Supabase
1. Создай проект в Supabase.
2. Открой **Project Settings → API**.
3. Скопируй **Project URL** и **anon/public key**. Не используй `service_role` key.

## 2. Заполнить config.js
В GitHub открой `config.js` и укажи значения:
```js
window.VEYLO_CONFIG = {
  SUPABASE_URL: "https://YOUR-PROJECT.supabase.co",
  SUPABASE_ANON_KEY: "YOUR_SUPABASE_ANON_PUBLIC_KEY"
};
```
Anon/public key предназначен для клиентского приложения; безопасность обеспечивают RLS policies. Никогда не помещай `service_role` key в браузерный код или публичный репозиторий.

## 3. Выполнить SQL
1. В Supabase открой **SQL Editor → New query**.
2. Скопируй весь файл `supabase/schema.sql`.
3. Нажми **Run**.
4. Убедись, что запрос завершился без ошибок.

Схема создаёт профиль пользователя, приватный bucket `ipa-files`, политики доступа и серверный счётчик использования с квотой 10 GiB (10 × 1024³ байт) на аккаунт. Максимальный размер одного объекта в bucket — 1 GiB.

## 4. Настроить вход по email
В Supabase открой **Authentication → Providers → Email** и включи Email provider. Для первого теста можно оставить подтверждение email включённым; после регистрации нужно подтвердить письмо.

В **Authentication → URL Configuration** добавь URL опубликованного сайта в Site URL и Redirect URLs.

## 5. Настроить Apple ID (необязательно для первого теста)
В **Authentication → Providers → Apple** включи Apple и заполни данные Services ID, Team ID, Key ID и private key, полученные в Apple Developer. Без настроек Apple Developer кнопка Apple OAuth работать не будет. Redirect URL из Supabase нужно добавить в настройки Apple.

## 6. Проверить
- Зарегистрируй тестовый аккаунт по email.
- Подтверди почту, если подтверждение включено, и войди.
- Загрузи небольшой тестовый `.ipa`.
- Проверь список, скачивание и удаление.
- Проверь, что второй аккаунт не видит файлы первого.

## Важно
- Изменения сейчас находятся в ветке `feature/supabase-cloud-api`, не в `main`.
- Пока URL и anon/public key не внесены в `config.js`, приложение покажет предупреждение и не подключится.
- Не загружай настоящие приватные IPA, пока не проверены настройки проекта, RLS и квота.
- Квота применяется к загрузкам через Supabase Storage в bucket `ipa-files`; существующие объекты учитываются при повторном применении SQL.
