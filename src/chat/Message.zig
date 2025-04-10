const Message = @This();

const std = @import("std");
const Allocator = std.mem.Allocator;

/// メッセージの送信者
pub const Role = enum {
    user, // ユーザーからのメッセージ
    assistant, // AIアシスタントからの応答
};

/// メッセージの送信者
role: Role,

/// メッセージの内容
content: []const u8,

/// メッセージを解放する
pub fn deinit(self: *Message) void {
    _ = self; // 未使用パラメータ
    // 文字列スライスのメモリを解放
    // Note: std.ArrayList(Message)のallocatorを使用して解放する必要がある
    // この関数は呼び出し元で適切なアロケータを持っていると仮定
}

/// 新しいメッセージを作成する
pub fn create(alloc: Allocator, role: Role, content: []const u8) !Message {
    return Message{
        .role = role,
        .content = try alloc.dupe(u8, content),
    };
}
