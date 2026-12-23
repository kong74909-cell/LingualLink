/**
 * Chats between friends, kept by the chat_* functions in 0009_friend_chat.sql.
 * Message bodies are encrypted before they get here. `fail` turns a database
 * error into the API's error.
 */
export function friendChatStore(supabase, fail) {
  async function call(name, args) {
    const { data, error } = await supabase.rpc(name, args);
    return error ? fail(error) : data;
  }

  return {
    openChat: (chatId, a, b) => call('chat_open', { p_chat: chatId, p_a: a, p_b: b }),
    /** Deletes the chat of two people. Resolves to its id, or null. */
    closeChat: (a, b) => call('chat_close', { p_a: a, p_b: b }),
    /** Resolves to null when the member has no such chat. */
    readChat: (userId, chatId, { after, before, limit }) =>
      call('chat_read', {
        p_user: userId, p_chat: chatId, p_after: after ?? null, p_before: before ?? null, p_limit: limit,
      }),
    /** Resolves to null when the member has no such chat. */
    sendChat: (userId, chatId, clientId, body) =>
      call('chat_send', { p_user: userId, p_chat: chatId, p_client: clientId, p_body: body }),
    seenChat: (userId, chatId, upTo) => call('chat_seen', { p_user: userId, p_chat: chatId, p_upto: upTo }),
    listChats: (userId) => call('chat_overview', { p_user: userId }),
    countUnread: (userId) => call('chat_unread', { p_user: userId }),
    watchChats: (chatIds) => call('chat_watch', { p_chats: chatIds }),
  };
}
