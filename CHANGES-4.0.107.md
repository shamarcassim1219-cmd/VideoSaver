# 4.0.107 (on top of 4.0.106)

Chat screen (WhatsApp):
- Swipe a message to the right (or long-press > Reply) to reply to it. The quote shows above the message.
- Long-press your own text message > Edit (WhatsApp allows 15 minutes) or Delete for everyone.
- When someone edits a message, it shows "edited - see before"; tap it to see the earlier text(s).
Server: bot.js (sendText with reply, editMsg, deleteMsg, quote capture), server.js (/api/chat/edit, /api/chat/delete).
