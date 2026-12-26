"""Точка входа: запуск бота модерации предложений.

Что делает при старте:

1. Читает конфигурацию из ``.env`` / окружения (``app.config.Settings``).
   Если переменных не хватает — падает сразу с понятным сообщением,
   а не «молча» потом в рантайме.
2. Открывает (создаёт при необходимости) SQLite-очередь.
3. Собирает Bot + Dispatcher, кладёт ``settings``/``storage``/``service``/
   ``media_group_buffer`` в workflow-data — их подхватывают хэндлеры
   как аргументы (``settings: Settings`` и т.д.).
4. Регистрирует middleware антиспама на пользовательский роутер.
5. Стартует long polling. Webhook здесь не нужен: polling проще
   запускать локально/на маленьком VPS, а для webhook понадобится
   публичный HTTPS.

Запуск: ``python bot.py`` (см. пошаговую инструкцию в README.md).
"""

from __future__ import annotations

import asyncio
import logging

from aiogram import Bot, Dispatcher
from aiogram.client.default import DefaultBotProperties
from aiogram.enums import ParseMode
from aiogram.types import ErrorEvent

from app.config import Settings
from app.handlers import admin_router, user_router
from app.middlewares import RateLimiter, RateLimitMiddleware
from app.services import MediaGroupBuffer, ModerationService
from app.storage import Storage

logger = logging.getLogger(__name__)


def setup_logging(level: str) -> None:
    logging.basicConfig(
        level=getattr(logging, level.upper(), logging.INFO),
        format="%(asctime)s | %(levelname)-8s | %(name)s | %(message)s",
    )


async def main() -> None:
    # --- Конфигурация -------------------------------------------------
    try:
        settings = Settings.from_env(".env")
    except ValueError as exc:
        # Не показываем трейсбек пользователю: это ошибка настройки,
        # а не баг. Подсказываем, что делать, и выходим с кодом 1.
        raise SystemExit(
            f"❌ Ошибка конфигурации: {exc}\n"
            "Заполните .env по примеру .env.example (см. README) и запустите снова."
        ) from None

    setup_logging(settings.log_level)
    logger.info(
        "Запуск бота модерации (ADMIN_ID=%s, CHANNEL_ID=%s)",
        settings.admin_id,
        settings.channel_id,
    )

    # --- Очередь модерации ---------------------------------------------
    storage = Storage(settings.database_path)
    await storage.init()

    # --- Bot и сервис ---------------------------------------------------
    # DefaultBotProperties: все наши служебные сообщения шлём в HTML.
    # Пользовательские тексты при переотправке идут сущностями с
    # parse_mode=None (см. services._send_item), поэтому их
    # форматирование от этого не страдает.
    bot = Bot(
        token=settings.bot_token,
        default=DefaultBotProperties(parse_mode=ParseMode.HTML),
    )
    service = ModerationService(bot=bot, settings=settings, storage=storage)
    media_group_buffer = MediaGroupBuffer(
        service=service, timeout=settings.media_group_timeout
    )

    # --- Dispatcher и роутеры ------------------------------------------
    dp = Dispatcher()
    # Workflow-data: попадут в хэндлеры по именам аргументов.
    dp["settings"] = settings
    dp["storage"] = storage
    dp["service"] = service
    dp["media_group_buffer"] = media_group_buffer

    # Антиспам — middleware пользовательского роутера
    # (администраторский роутер под лимит не подпадает).
    user_router.message.middleware.register(
        RateLimitMiddleware(
            limiter=RateLimiter(
                limit=settings.rate_limit_count,
                window=settings.rate_limit_window,
            ),
            admin_id=settings.admin_id,
        )
    )

    # Сначала admin (команды и кнопки), потом user с catch-all.
    dp.include_router(admin_router)
    dp.include_router(user_router)

    @dp.errors()
    async def on_error(event: ErrorEvent) -> bool:
        """Глобальный обработчик необработанных исключений update'ов.

        Логируем всё (бот не должен падать из-за одного битого update'а)
        и возвращаем True — update считается обработанным.
        """
        logger.exception(
            "Необработанная ошибка при обработке update: %s",
            event.update,
            exc_info=event.exception,
        )
        return True

    # --- Polling ---------------------------------------------------------
    try:
        # Сбрасываем webhook (если раньше бот работал через webhook) —
        # иначе polling молча не будет получать update'ы.
        await bot.delete_webhook(drop_pending_updates=True)
        logger.info("Бот запущен, long polling... (Ctrl+C для остановки)")
        await dp.start_polling(
            bot,
            allowed_updates=dp.resolve_used_update_types(),
        )
    finally:
        # Аккуратная остановка: отменяем таймеры альбомов и закрываем ресурсы.
        await media_group_buffer.close()
        await storage.close()
        await bot.session.close()
        logger.info("Бот остановлен")


if __name__ == "__main__":
    asyncio.run(main())
