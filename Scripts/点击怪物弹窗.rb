# encoding: utf-8
#==============================================================================
# ■ 点击怪物弹窗by Road
#------------------------------------------------------------------------------
#    点击地图上的怪物后，会在其上方弹出一个窗口
#==============================================================================

class Window_MapEnemy < Window_Base
  def initialize
    super(0, 0, 32, 32)
    self.visible = false
    self.opacity = 196
    self.z = 9997
  end
  
  def update
    # 右击或移动时隐藏窗口
    if Mouse_by_Road.rightclick? || $game_player.moving?
      self.visible = false
      return
    end
    # 单击地图上的怪物事件时刷新显示
    if Mouse_by_Road.leftclick?
      refresh
      return
    end
  end
  
  def refresh
    # 检测单击位置是否处于地图中央480*480的位置且为怪物
    mx = Mouse_by_Road.x
    my = Mouse_by_Road.y
    if mx < 160 || mx > 640 || my < 0 || my >= 480
      self.visible = false
      return
    end
    map_ox = $game_map.display_x / 4
    map_oy = $game_map.display_y / 4
    mapx = Integer((mx + map_ox) / 32)
    mapy = Integer((my + map_oy) / 32)
    event = $game_map.events[$game_map.check_event(mapx, mapy)]
    if event == nil || event.name[0, 6] != "怪物"
      self.visible = false
      return
    end
    # 描绘内容
    e = $event_enemy[event.id]
    if e != nil
      self.contents = Bitmap.new(320, 480)
      self.contents.font.size = 16
      self.contents.set_text("实际生命 "+e.got_emaxhp.to_s,0, 0)
      self.contents.set_text("实际攻击 "+e.got_ea.to_s,0, 16)
      self.contents.set_text("实际防御 "+e.got_ed.to_s,0, 32)
      self.contents.set_text("实际攻速 "+e.got_ecombo.to_s+"%",160, 0)
      self.contents.set_text("实际护甲 "+e.got_eshield[0].to_s,160, 16)
      mokang = Integer((1-e.got_enomagic)*1000) / 10.0
      self.contents.set_text("实际:魔抗 "+mokang.to_s+"%",160, 32)
      writey = 48
      hunt = $event_enemy_hunt[event.id]
      if hunt != nil
        str = "支援列表："
        for i0 in 0 ... hunt.size
          data = hunt[i0]
          break if data == "|"
          str += ", " if i0 > 0
          str += $data_enemies[data].name.split(":")[0]
        end
        if i0 > 1 || i0 == hunt.size - 1
          self.contents.set_text(str, 0, writey)
          strsize = self.contents.text_size(str).width
          writey += 16 * ((strsize-1)/320+1)
        end
        for i in i0 + 1 ... hunt.size
          data = hunt[i]
          name = $data_skills[data[0]].name.split(":")[0]
          fromid = $game_map.events[data[2]].name[6, name.length - 6].to_i
          from = $data_enemies[fromid].name.split(":")[0]
          self.contents.draw_text(0,writey,320,16,"受到来自 #{from} 的 #{name} 效果")
          writey += 16
        end
      end
      # 根据实际高度调整窗口位置
      bitmap = self.contents.clone
      self.contents = Bitmap.new(320, writey)
      self.contents.blt(0, 0, bitmap, self.contents.rect)
      self.x = mx - 176
      self.y = my - writey - 32
      self.y = my if self.y < 0
      self.width = 352
      self.height = writey + 32
      self.visible = true
    end
  end
end
# 添加窗口到Scene_Map中
class Scene_Map
  alias main_without_enemywindow main
  def main
    @enemywindow = Window_MapEnemy.new
    main_without_enemywindow
    @enemywindow.dispose
  end
  
  alias update_without_enemywindow update
  def update
    @enemywindow.update
    update_without_enemywindow
  end
end

#==============================================================================
# ■ Mouse_by_Road
#------------------------------------------------------------------------------
# 　添加鼠标支持
#==============================================================================
module Mouse_by_Road
  # 读取鼠标信息
  GetCursorPos = Win32API.new('user32', 'GetCursorPos', 'P', 'I')
  ScreenToClient = Win32API.new('user32', 'ScreenToClient', %W(L P), 'I')
  @cursor_pos = [-1, -1]
  @last_cursor_pos = [-1, -1]
  #--------------------------------------------------------------------------
  # ● 更新
  #--------------------------------------------------------------------------
  module_function
  def update
    # 更新鼠标位置信息
    @last_cursor_pos = @cursor_pos
    cursorpos = 0.chr * 8
    if GetCursorPos.call(cursorpos) != 0
      if ScreenToClient.call(Graphics::HWND, cursorpos) != 0
        @cursor_pos = cursorpos.unpack("ll")
      end
    end
  end
  #--------------------------------------------------------------------------
  # ● 检测鼠标是否在游戏屏幕内
  #--------------------------------------------------------------------------
  def in_screen?
    game_rect = Rect.new(0, 0, 800, 480)
    return x >= 0 && x < game_rect.width && y >= 0 && y < game_rect.height
  end
  #--------------------------------------------------------------------------
  # ● 检测鼠标是否移动
  #--------------------------------------------------------------------------
  def moving?
    return @last_cursor_pos != @cursor_pos
  end
  #--------------------------------------------------------------------------
  # ● 检测鼠标是否点击
  #--------------------------------------------------------------------------
  def leftclick?
    return in_screen? && Kboard.trigger?(1)
  end
  def rightclick?
    return in_screen? && Kboard.trigger?(2)
  end
  def midclick?
    return in_screen? && Kboard.trigger?(3)
  end
  #--------------------------------------------------------------------------
  # ● 检测鼠标滚轮状态
  #    nil = 未活动， 1 = 向前滚动， -1 = 向后滚动
  #--------------------------------------------------------------------------
  def wheel
    wheel = nil
    
    return wheel
  end
  #--------------------------------------------------------------------------
  # ● 检测鼠标是否活动
  #--------------------------------------------------------------------------
  def active?
    active = in_screen? || moving? || wheel || leftclick? || rightclick? ||
             midclick?
    return active
  end
  #--------------------------------------------------------------------------
  # ● 鼠标坐标
  #--------------------------------------------------------------------------
  def x
    return @cursor_pos[0]
  end
  def y
    return @cursor_pos[1]
  end
end
module Input
  class << self
    alias update_without_mouse update
    def update
      update_without_mouse
      Mouse_by_Road.update
    end
  end
end

#==============================================================================
# ■ 基础插件by Road
#==============================================================================

class Numeric
  Digits = []
  Digits[1] = ["", "万", "亿", "兆", "京"]
  def to_text(type = 1)
    num = self
    if num < 0
      num_write = -num
      write_s = "-"
    else
      num_write = num
      write_s = ""
    end
    digit = 0
    decimal = "0"
    if num_write > 99999 # 10万以下直接显示原始数字
      num_write = Integer(num_write)
      case type
      when 1 # 中文数位 10^4一位
        num2 = num_write
        while num2 / 10000 >= 1
          num2 = num2 / 10000
          digit +=1
          # 保留至少4位有效数字
          if num2 < 10
            decimal = "000"
            d1 = (num_write / 10) % 1000
            d2 = d1.to_s.size
            decimal[-d2, d2] = d1.to_s
          elsif num2 < 100
            decimal = "00"
            d1 = (num_write / 100) % 100
            d2 = d1.to_s.size
            decimal[-d2, d2] = d1.to_s
          elsif num2 < 1000
            decimal = ((num_write / 1000) % 10).to_s
          end
          num_write = num2.to_i
        end
      end
    end
    write_s = write_s + num_write.to_s
    write_s = write_s + "." + decimal if decimal.to_i > 0
    write_s = write_s + Digits[type][digit]
    return write_s
  end
end
class String
  def to_num
    return self if self[/[^0-9\.]/]
    if self[/\./]
      return self.to_f
    else
      return self.to_i
    end
  end
end
class Bitmap
  def set_text(text, writex = 0, writey = 0, setx = 0,
    pagewidth = self.width, rowspace = 0)
    maxtextx = 0
    maxtexty = 0
    maxlinesize = self.height
    # 设置描绘单行文本的Bitmap
    line_bitmap = Bitmap.new(self.width, self.height + maxlinesize)
    line_bitmap.font = font.clone
    linesize = font.size
    linehead = true
    # 设置相关的块，方便后续调用
    # 换页
    newpage = Proc.new{
      maxtexty = writey if writey > maxtexty
      setx += pagewidth + 8
      writey = 0
    }
    # 换行
    newline = Proc.new{
      # 根据真正的行高调整位置
      maxtextx = writex if writex > maxtextx
      bltx = writex + setx
      blty = writey
      newpage.call if writey + linesize + rowspace / 2 > self.height
      blt(writex + setx - bltx, writey - blty + linesize - maxlinesize,
        line_bitmap, line_bitmap.rect)
      line_bitmap.clear
      writex = 0
      writey += linesize + rowspace
      linesize = line_bitmap.font.size
      linehead = true
    }
    # 描绘文本（返回txthand）
    draw_txt = Proc.new{ |txt, txthand|
      # 描绘字符
      charlength = 1
      if txt[txthand] != nil
        # 获取字符长度（UTF-8）
        byte = txt[txthand]
        if byte < 128
          charlength = 1
        else
          charlength = 0
          bit = 128
          while byte > bit
            byte -= bit
            bit = bit >> 1
            charlength += 1
          end
        end
        # 数字内容合并处理
        if txt[txthand, 1][/[0-9\+\-\.\%]/]
          char = txt[txthand + 1, 1]
          while char[/[0-9\+\-\.\%]/]
            charlength += 1
            char = txt[txthand + charlength, 1]
            break if char == nil
          end
        end
        char = txt[txthand, charlength]
        char = char.to_num.to_text unless char == char.to_num
        textsize = line_bitmap.font.size
        textwidth = line_bitmap.text_size(char).width
        newline.call if writex + textwidth > pagewidth
        linesize = textsize if textsize > linesize
        line_bitmap.draw_text(writex + setx,
          writey + maxlinesize - textsize, textwidth, textsize, char)
        writex += textwidth
        txthand += charlength
      else
        txthand += 1
      end
      linehead = false
      txthand
    }
    # 单字符循环处理
    texthand = 0
    last_color = line_bitmap.font.color.clone
    loop do
      # 处理并删掉\X[xxx]
      while text[texthand, 1] == "\\"
        text.sub!(/\\(\w+)/, "")
        kind = $1.upcase
        if text[texthand, 1] == "["
          text.sub!(/\[(.*?)\]/, "")
          str = $1
          kindnum = str.empty? ? nil : str.to_num
        else
          kindnum = 0
        end
        case kind
        when "C" # 设置颜色（无参数表示还原上一个颜色）
          if kindnum == nil
            line_bitmap.font.color = last_color
          else
            last_color = line_bitmap.font.color.clone
            line_bitmap.font.color = text_color(kindnum)
          end
        when "S" # 设置字体大小
          line_bitmap.font.size = kindnum
          linesize = kindnum if linehead
        when "N" # 换行
          newline.call
        end
      end
      # 处理换行
      if text[texthand, 1] == "\n"
        newline.call
        texthand += 1
        next
      end
      # 描绘字符
      texthand = draw_txt.call(text, texthand)
      break if texthand > text.size
    end
    newline.call
    maxtexty = writey if writey > maxtexty
    self.font = line_bitmap.font
    return [maxtextx, maxtexty, setx]
  end
end

#==============================================================================
# ■ 怪物弹窗插件by Road
#==============================================================================

module EnemyReady
  class << self
    alias refresh_nomapenemywindow refresh
    def refresh
      $event_enemy = {}
      $event_enemy_hunt = {}
      refresh_nomapenemywindow
    end
  end
end
class Map_damage
  alias refresh_nomapenemywindow refresh
  def refresh
    return unless refresh_nomapenemywindow 
    if enable?
      result=EnemyReady.hunter_damage
      $game_map.events.each_value{ |value|
        event = value.event
        name = event.name
        if result[event.id]!=nil
          sign=result[event.id].index("|") 
          if sign==nil
            e=Enemy_property.new(result[event.id],event.id)
          else
            e=Enemy_property.new(result[event.id][0,sign],event.id,result[event.id][sign+1,result[event.id].size-sign-1])
          end
          $event_enemy[event.id] = e
          $event_enemy_hunt[event.id] = result[event.id]
        elsif name[0, 6] == "怪物" && value.character_name !="" && value.opacity>0
          enemyid = name[6, name.length - 6].to_i
          $event_enemy[event.id] = Enemy_property.new(enemyid, event.id)
        end
      }
    end
  end
end