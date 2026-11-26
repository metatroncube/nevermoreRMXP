# encoding: utf-8
#==============================================================================
# ■ Main
#------------------------------------------------------------------------------
# 　各定义结束后、从这里开始实际处理。
#==============================================================================
begin
 Font.default_name = (["黑体","新細明體","宋体","標楷體","Arial"])
 Graphics.frame_rate=$game_config.data("frame")+40
  # 生成场景对像 (标题画面)
  Graphics.freeze
  $scene = Scene_Title.new
  # $scene 为有效的情况下调用 main 过程
  while $scene != nil
    $scene.main
  end
  # 淡入淡出
  Graphics.transition(20)
rescue Errno::ENOENT
  # 补充 Errno::ENOENT 以外错误
  # 无法打开文件的情况下、显示信息后结束
  filename = $!.message.sub("No such file or directory - ", "")
  print("找不到文件 #{filename}。 ")
#rescue

#p $!
end