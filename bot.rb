require 'telegram/bot'
require 'dotenv/load'
require 'net/http'
require 'json'
require 'uri'

TOKEN = ENV['TELEGRAM_BOT_TOKEN']
STATS_FILE = 'user_stats.json'

if TOKEN.nil? || TOKEN.empty?
  puts 'Помилка: не знайдено TELEGRAM_BOT_TOKEN у файлі .env'
  exit 1
end

# Завантаження та збереження статистики натискань (збереження даних у JSON)
def load_stats
  return {} unless File.exist?(STATS_FILE)

  JSON.parse(File.read(STATS_FILE))
rescue JSON::ParserError
  {}
end

def increment_user_clicks(user_id)
  stats = load_stats
  key = user_id.to_s
  stats[key] = (stats[key] || 0) + 1
  File.write(STATS_FILE, JSON.pretty_generate(stats))
  stats[key]
end

# Отримання актуального курсу валют із публічного API НБУ (зовнішній API + обробка помилок)
def fetch_nbu_rates
  uri = URI('https://bank.gov.ua/NBUStatService/v1/statdirectory/exchange?json')
  http = Net::HTTP.new(uri.host, uri.port)
  http.use_ssl = true
  http.open_timeout = 5
  http.read_timeout = 5

  response = http.get(uri.request_uri)
  return 'Не вдалося отримати дані від сервера НБУ.' unless response.is_a?(Net::HTTPSuccess)

  data = JSON.parse(response.body)
  usd = data.find { |item| item['cc'] == 'USD' }
  eur = data.find { |item| item['cc'] == 'EUR' }

  "Курс НБУ на #{usd['exchangedate']}:\n" \
  "🇺🇸 USD: #{usd['rate'].round(2)} грн\n" \
  "🇪🇺 EUR: #{eur['rate'].round(2)} грн"
rescue StandardError => e
  "Помилка під час запиту до API: #{e.message}"
end

# Клавіатури (Inline Keyboard)
def main_menu_keyboard
  kb = [
    [
      Telegram::Bot::Types::InlineKeyboardButton.new(text: '💱 Курс валют (API)', callback_data: 'rates'),
      Telegram::Bot::Types::InlineKeyboardButton.new(text: '📊 Моя статистика', callback_data: 'stats')
    ],
    [
      Telegram::Bot::Types::InlineKeyboardButton.new(text: '⚙️ Додаткові опції', callback_data: 'submenu')
    ],
    [
      Telegram::Bot::Types::InlineKeyboardButton.new(text: 'ℹ️ Про бота', callback_data: 'about')
    ]
  ]
  Telegram::Bot::Types::InlineKeyboardMarkup.new(inline_keyboard: kb)
end

def submenu_keyboard
  kb = [
    [
      Telegram::Bot::Types::InlineKeyboardButton.new(text: '🎲 Випадкове число (1-100)', callback_data: 'random_num')
    ],
    [
      Telegram::Bot::Types::InlineKeyboardButton.new(text: '🕒 Поточний час сервера', callback_data: 'server_time')
    ],
    [
      Telegram::Bot::Types::InlineKeyboardButton.new(text: '⬅️ Назад до головного меню', callback_data: 'back_main')
    ]
  ]
  Telegram::Bot::Types::InlineKeyboardMarkup.new(inline_keyboard: kb)
end

def back_keyboard
  kb = [
    [
      Telegram::Bot::Types::InlineKeyboardButton.new(text: '⬅️ Назад до меню', callback_data: 'back_main')
    ]
  ]
  Telegram::Bot::Types::InlineKeyboardMarkup.new(inline_keyboard: kb)
end

puts 'Бот успішно запущений та очікує на повідомлення...'

Telegram::Bot::Client.run(TOKEN) do |bot|
  bot.listen do |update|
    case update
    # Обробка натискань на inline-кнопки (CallbackQuery)
    when Telegram::Bot::Types::CallbackQuery
      chat_id = update.message.chat.id
      message_id = update.message.message_id
      clicks = increment_user_clicks(update.from.id)

      # Обов'язкове підтвердження натискання, щоб прибрати індикатор завантаження на кнопці
      bot.api.answer_callback_query(callback_query_id: update.id)

      case update.data
      when 'rates'
        bot.api.edit_message_text(
          chat_id: chat_id,
          message_id: message_id,
          text: fetch_nbu_rates,
          reply_markup: back_keyboard
        )
      when 'stats'
        bot.api.edit_message_text(
          chat_id: chat_id,
          message_id: message_id,
          text: "📊 Ваша статистика взаємодії:\nКористувач: #{update.from.first_name}\nКількість натискань кнопок: #{clicks}",
          reply_markup: back_keyboard
        )
      when 'submenu'
        bot.api.edit_message_text(
          chat_id: chat_id,
          message_id: message_id,
          text: '⚙️ Оберіть додаткову дію зі списку нижче:',
          reply_markup: submenu_keyboard
        )
      when 'random_num'
        bot.api.edit_message_text(
          chat_id: chat_id,
          message_id: message_id,
          text: "🎲 Згенероване число: #{rand(1..100)}",
          reply_markup: submenu_keyboard
        )
      when 'server_time'
        bot.api.edit_message_text(
          chat_id: chat_id,
          message_id: message_id,
          text: "🕒 Поточний час: #{Time.now.strftime('%d.%m.%Y %H:%M:%S')}",
          reply_markup: submenu_keyboard
        )
      when 'about'
        bot.api.edit_message_text(
          chat_id: chat_id,
          message_id: message_id,
          text: "ℹ️ Telegram-бот на Ruby (гем telegram-bot-ruby).\nДемонструє роботу Inline Keyboard, динамічне редагування повідомлень та інтеграцію з API НБУ.",
          reply_markup: back_keyboard
        )
      when 'back_main'
        bot.api.edit_message_text(
          chat_id: chat_id,
          message_id: message_id,
          text: '📋 Головне меню. Оберіть потрібний розділ:',
          reply_markup: main_menu_keyboard
        )
      end

    # Обробка текстових повідомлень та команд (Message)
    when Telegram::Bot::Types::Message
      next unless update.text

      case update.text
      when '/start'
        bot.api.send_message(
          chat_id: update.chat.id,
          text: "Вітаю, #{update.from.first_name}! 👋\nВведіть команду /menu, щоб відкрити інтерактивне меню з вбудованими кнопками."
        )
      when '/menu'
        bot.api.send_message(
          chat_id: update.chat.id,
          text: '📋 Головне меню. Оберіть потрібний розділ:',
          reply_markup: main_menu_keyboard
        )
      when '/help'
        bot.api.send_message(
          chat_id: update.chat.id,
          text: "Доступні команди:\n/start — початок роботи\n/menu — відкрити інтерактивне меню\n/help — довідка"
        )
      else
        bot.api.send_message(
          chat_id: update.chat.id,
          text: 'Невідома команда. Використайте /menu для відкриття кнопок або /help для довідки.'
        )
      end
    end
  end
end
