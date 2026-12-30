from studio import *
from PySide6.QtTest import QTest
from unittest.mock import patch
def wait(pred,timeout=60000):
    t=time.monotonic()
    while not pred():
        assert (time.monotonic()-t)*1000<timeout,w.status.text()
        QTest.qWait(50)
    QTest.qWait(80)
a=app()
with tempfile.TemporaryDirectory() as tmp:
    temp=Path(tmp)
    w=Studio();w.lib=Library(temp);w.show()
    w.auto.blockSignals(True);w.auto.setChecked(False);w.auto.blockSignals(False)
    QTest.qWait(400);print('platform',a.platformName(),flush=True)
    for i in range(5):
        w.nav[i].click();QTest.qWait(40)
        assert w.stack.currentIndex()==i
    w.page(0);w.advanced.click()
    for width in [570,835,980,1100,1260]:
        w.resize(width,820);QTest.qWait(30)
        assert not w.stack.currentWidget().horizontalScrollBar().maximum()
    for n,b in w.styles.items():
        b.click(); assert w.values()['style']==n
    for k,s in w.sliders.items():
        for i in range(140):s.setValue(s.minimum()+i%(s.maximum()-s.minimum()+1))
    w.norm.click();w.lang.setCurrentText('Español');w.voice.setCurrentIndex(1)
    w.choose('Seria');p=w.values()
    with patch.object(QInputDialog,'getText',return_value=('Temporal',True)):w.save()
    assert Library(temp).entries['Temporal']==p
    w.page(1)
    with patch.object(QInputDialog,'getText',return_value=('Duplicado',True)):w.nameit(False)
    with patch.object(QInputDialog,'getText',return_value=('Nuevo',True)):w.nameit(True)
    assert set(w.lib.entries)=={'Temporal','Nuevo'}
    f=str(temp/'test.json')
    with patch.object(QFileDialog,'getSaveFileName',return_value=(f,'')):w.exportfile()
    with patch.object(QMessageBox,'question',return_value=QMessageBox.Yes):w.delete()
    with patch.object(QFileDialog,'getOpenFileName',return_value=(f,'')),patch.object(QInputDialog,'getText',return_value=('Recuperado',True)):w.importfile()
    assert w.lib.entries['Recuperado']==p
    print('profiles, controls OK',flush=True)
    w.load(ORIGINAL);w.page(0);w.text.setPlainText('Hola, soy Rory.')
    w.render();QTest.qWait(120);w.stop();assert not w.busy
    w.render()
    for i in range(55):w.sliders['speed'].setValue(65+i)
    wait(lambda:not w.busy)
    assert not w.pcm,w.status.text()
    w.choose('Alegre');w.render()
    wait(lambda:not w.busy);assert w.pcm,w.status.text()
    b=w.pcm;w.grab().save('/tmp/rvs-generated.png')
    w.a.click();wait(lambda:not w.busy)
    assert w.player and b!=w.pcm and w.pcm,w.status.text()
    QTest.qWait(400);w.stopbutton.click();assert not w.player
    w.b.click();assert w.player and w.pcm==b
    wait(lambda:not w.player,10000);assert 'terminada' in w.status.text(),w.status.text()
    path=temp/'audio.wav'
    with patch.object(QFileDialog,'getSaveFileName',return_value=(str(path),'')):w.wavsave()
    with wave.open(str(path)) as f:assert f.getframerate()==24000 and f.readframes(f.getnframes())==b
    print('A/B, playback, stop, WAV, fast change OK',flush=True)
    w.close()
