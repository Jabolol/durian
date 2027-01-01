    .const_data
    .globl _durian_shaders
    .globl _durian_shaders_end
    .globl _durian_scripts
    .globl _durian_scripts_end
_durian_shaders:
    .incbin "shaders/common.metal"
    .incbin "shaders/copy/swizzle.metal"
    .incbin "shaders/draw/present.metal"
    .incbin "shaders/copy/transfer.metal"
    .incbin "shaders/draw/clear.metal"
    .incbin "shaders/draw/condition.metal"
    .incbin "shaders/tween/partner.metal"
    .incbin "shaders/tween/pose.metal"
    .incbin "shaders/tween/camera.metal"
    .incbin "shaders/tween/tween.metal"
_durian_shaders_end:
_durian_scripts:
    .incbin "shaders/common.metal"
    .incbin "shaders/tween/partner.metal"
    .incbin "shaders/script/machine.metal"
    .incbin "shaders/script/calculate.metal"
    .incbin "shaders/script/picture.metal"
    .incbin "shaders/script/memory.metal"
    .incbin "shaders/script/play.metal"
    .incbin "shaders/script/stage.metal"
_durian_scripts_end:
    .byte 0
