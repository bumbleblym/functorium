"""The level and milestone selectors acknowledge a press before opening."""


def check_press(page):
    picker = page.locator('.position')
    before = page.locator('#frontier').evaluate('e=>e.scrollTop')
    # Exercise touch capture, including a drag that leaves and returns to
    # the button. Some platforms still deliver a click on release.
    assert picker.evaluate("""button=>{
      const box=button.getBoundingClientRect()
      const x=box.left+box.width/2,y=box.top+box.height/2
      const send=(type,dx=0)=>button.dispatchEvent(new PointerEvent(type,{
        bubbles:true,cancelable:true,pointerId:23,pointerType:'touch',
        isPrimary:true,clientX:x+dx,clientY:y}))
      const tint=()=>+getComputedStyle(button,'::after').opacity
      for(const event of ['pointermove','pointercancel','lostpointercapture']){
        if(tint() || !send('pointerdown') || tint()!==1)return false
        if(!send(event,box.width) || tint())return false
        send('pointerup')
        button.dispatchEvent(new MouseEvent('click',{bubbles:true,detail:1}))
        if(button.getAttribute('aria-expanded')!=='false')return false
      }
      return true
    }"""), 'Cancelled touch opened the picker or left feedback behind'
    # Compare the real button with the pointer hovering in both images.
    picker.hover()
    idle = picker.screenshot()
    page.mouse.down()
    try:
        assert picker.get_attribute('aria-expanded') == 'false'
        assert picker.screenshot() != idle, 'No feedback while holding the picker'
    finally:
        page.mouse.up()
    page.wait_for_function("()=>document.querySelector('.stopWheel') && !document.querySelector('.stations.moving')")
    page.keyboard.press('Escape')
    page.locator('.stopWheel').wait_for(state='detached')
    assert picker.evaluate("b=>b===document.activeElement && !b.classList.contains('pressed')")
    assert page.locator('#frontier').evaluate('e=>e.scrollTop') == before
