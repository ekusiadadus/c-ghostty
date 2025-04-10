// チャットパネルはGhosttyの拡張機能として実装され、
// ターミナルUIの右側にオーバーレイ表示されます。
// OpenAI、Claude、ローカルLLMなどとのチャットを可能にします。
const Chat = @This();

const std = @import("std");
const assert = std.debug.assert;
const Allocator = std.mem.Allocator;
const Surface = @import("../Surface.zig");
const font = @import("../font/main.zig");
const input = @import("../input.zig");
const renderer = @import("../renderer.zig");
const terminal = @import("../terminal/main.zig");
const Message = @import("Message.zig");

/// チャットパネルの状態
const State = enum {
    idle, // チャットパネルは非表示
    visible, // チャットパネルは表示中
    loading, // APIリクエスト処理中
};

/// 表示中のサーフェス
surface: *Surface,

/// メッセージの履歴
messages: std.ArrayList(Message),

/// 入力中のテキスト
input_buffer: std.ArrayList(u8),

/// パネルがフォーカスを持っているか
focused: bool = false,

/// パネルの状態
state: State = .idle,

/// パネルの幅（Surface幅に対する割合、0.0-1.0）
width_ratio: f32 = 0.3,

/// スクロール位置
scroll_offset: usize = 0,

/// 初期化関数
pub fn init(alloc: Allocator, surface: *Surface) !Chat {
    return Chat{
        .surface = surface,
        .messages = std.ArrayList(Message).init(alloc),
        .input_buffer = std.ArrayList(u8).init(alloc),
        .state = .idle,
    };
}

/// リソース解放
pub fn deinit(self: *Chat) void {
    for (self.messages.items) |*msg| {
        msg.deinit();
    }
    self.messages.deinit();
    self.input_buffer.deinit();
}

/// チャットパネルの表示切替
pub fn toggle(self: *Chat) !void {
    switch (self.state) {
        .idle => {
            self.state = .visible;
            self.focused = true;
        },
        .visible, .loading => {
            self.state = .idle;
            self.focused = false;
        },
    }
}

/// キー入力ハンドラ
pub fn onKey(self: *Chat, key: input.Key, mods: input.Mods, action: input.Action) !bool {
    _ = mods; // 未使用パラメータ

    if (!self.focused) return false;
    if (action != .press and action != .repeat) return false;

    // Escキーでパネルを閉じる
    if (key.translated == .escape and action == .press) {
        try self.toggle();
        return true;
    }

    // Enterキーでメッセージ送信
    if (key.translated == .@"return" and action == .press) {
        if (self.input_buffer.items.len > 0) {
            try self.sendMessage();
        }
        return true;
    }

    // バックスペースで文字削除
    if (key.translated == .backspace and (action == .press or action == .repeat)) {
        if (self.input_buffer.items.len > 0) {
            _ = self.input_buffer.pop();
        }
        return true;
    }

    return false;
}

/// テキスト入力
pub fn onText(self: *Chat, text: []const u8) !bool {
    if (!self.focused) return false;

    try self.input_buffer.appendSlice(text);
    return true;
}

/// メッセージ送信処理
pub fn sendMessage(self: *Chat) !void {
    const input_text = self.input_buffer.items;
    if (input_text.len == 0) return;

    // ユーザーメッセージを追加
    try self.messages.append(.{
        .role = .user,
        .content = try self.messages.allocator.dupe(u8, input_text),
    });

    // 入力バッファをクリア
    self.input_buffer.clearRetainingCapacity();

    // ロード状態に設定
    self.state = .loading;

    // TODO: 実際のLLMバックエンドとの通信を実装
    // 仮の応答を追加
    try self.messages.append(.{
        .role = .assistant,
        .content = try self.messages.allocator.dupe(u8, "これはテスト応答です。実際のLLM統合がここに実装されます。"),
    });

    self.state = .visible;
}

/// パネル描画
pub fn draw(self: *const Chat, r: *renderer.Renderer) !void {
    if (self.state == .idle) return;

    const surface_width = self.surface.width;
    const surface_height = self.surface.height;

    // パネル幅を計算（サーフェス幅の一定割合）
    const panel_width_f = @as(f32, @floatFromInt(surface_width)) * self.width_ratio;
    const panel_width: u32 = @intFromFloat(panel_width_f);
    const panel_x = surface_width - panel_width;

    // 背景描画
    try r.drawRect(panel_x, 0, panel_width, surface_height, .{ .r = 0, .g = 0, .b = 0, .a = 200 });

    // メッセージ表示
    const y_pos_start: i32 = @intCast(@as(i32, @intCast(surface_height)) - 60); // 入力欄の上から描画開始
    var y_pos = y_pos_start;

    // メッセージを逆順（新しいものが下）に表示
    var i: usize = self.messages.items.len;
    while (i > 0) {
        i -= 1;
        const msg = self.messages.items[i];

        // ロールに応じた色を設定
        const color = switch (msg.role) {
            .user => .{ .r = 200, .g = 200, .b = 255, .a = 255 },
            .assistant => .{ .r = 255, .g = 255, .b = 200, .a = 255 },
        };

        // テキスト描画（簡易実装）
        try r.drawText(msg.content, panel_x + 10, y_pos, color);

        // 次のメッセージ位置
        y_pos -= 30; // 仮の高さ、実際には文字列の高さに基づいて計算する必要あり

        // 画面外に出たら描画終了
        if (y_pos < 0) break;
    }

    // 入力欄
    try r.drawRect(panel_x, surface_height - 50, panel_width, 40, .{ .r = 30, .g = 30, .b = 30, .a = 255 });

    // 入力中テキスト
    try r.drawText(self.input_buffer.items, panel_x + 10, surface_height - 35, .{ .r = 255, .g = 255, .b = 255, .a = 255 });

    // ロード中表示
    if (self.state == .loading) {
        try r.drawText("応答を生成中...", panel_x + 10, 10, .{ .r = 200, .g = 200, .b = 200, .a = 255 });
    }
}
