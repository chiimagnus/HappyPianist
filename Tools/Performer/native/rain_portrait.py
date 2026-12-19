"""Calibrated, local portrait study for the seated Rain donor; units are metres."""
import numpy as np


def _gauss(x, center, spread):
    return np.exp(-((x-center)/spread)**2)


def head_coordinates(points, feature, *, forward_lids=False, portrait=True):
    """In seated Blender world (stage x, -stage z, stage y)."""
    points=np.asarray(points, dtype=np.float64)
    result=points.copy()
    x,y,z=points.T
    ax=np.abs(x)
    # Fade out smoothly before the ear / skull / neck. Nothing crosses the
    # seam to the body or moves the eye spheres, teeth or tongue.
    front=np.clip((y+.536)/.089,0,1)
    front=front*front*(3-2*front)
    if feature in {"head","eyelashes"}:
        orbit=_gauss(ax,.052,.033)*_gauss(z,1.149,.039)
        if forward_lids:
            # Keep relaxed eyelids following the eye's new seated aim.
            # Fade at the canthi/brows; leave the iris and eye bone to the
            # rig rather than sliding the pupil as a texture.
            follow = _gauss(ax, .052, .031) * _gauss(z, 1.148, .046) * front
            result[:,2] -= .0074*follow
    if not portrait:
        return result
    if feature in {"head","eyelashes"}:
        # Keep the upper lid off the iris: the resting gaze should stay alert.
        lid = np.where(z >= 1.146, .12, .19)
        arch = _gauss(ax,.061,.020) * _gauss(z,1.166,.017)
        result[:,2] += ((.0006 - lid*(z-1.146))*orbit + .0018*arch)*front
        result[:,1]+= .0012*orbit*front
    if feature=="eyelashes":
        outer=_gauss(ax,.085,.015)*_gauss(z,1.147,.020)
        result[:,0]-= np.sign(x)*.0023*outer
        result[:,2]-= (z-1.147)*.19*outer
        result[:,1]-= .0009*outer
    if feature=="eyes":
        # Only the last millimetres of the outer sclera move underneath the
        # eyelid. Do not flatten the center of the iris or move the eye bones.
        result[:,1]-= .0025*_gauss(ax,.082,.013)*_gauss(z,1.145,.022)*front
    if feature=="eyebrows":
        # Soften the heavy inner blocks without lifting the expression.
        arch=1.182-.014*np.clip((ax-.065)/.027,0,1)
        result[:,2]-=(z-arch)*.08 + .0023*_gauss(ax,.054,.040)
        result[:,1]+=.0028
    if feature=="head":
        cheek=_gauss(ax,.073,.035)*_gauss(z,1.105,.037)
        jaw=_gauss(ax,.073,.041)*_gauss(z,1.048,.021)
        chin=_gauss(ax,0,.030)*_gauss(z,1.023,.020)
        bridge=_gauss(ax,0,.021)*_gauss(z,1.132,.025)
        tip=_gauss(ax,0,.022)*_gauss(z,1.104,.020)
        lip=_gauss(ax,0,.038)*_gauss(z,1.066,.019)
        alar=_gauss(ax,.018,.009)*_gauss(z,1.097,.011)
        result[:,0]+= np.sign(x)*front*(-.0042*jaw + .0062*cheek + .0018*alar)
        result[:,1]+= front*(.0045*cheek -.0082*bridge -.0027*tip -.0034*lip)
        corners=_gauss(ax,.031,.014)*_gauss(z,1.064,.012)
        result[:,2]+= front*(.0036*chin+.0016*corners)
    return result


def darken_iris(image):
    """Preserve luminance detail and affect only the blue donor iris."""
    rgba=np.empty(len(image.pixels),dtype=np.float32)
    image.pixels.foreach_get(rgba)
    channels=rgba.reshape((-1,4))
    # The donor sclera is essentially achromatic, as are pupil and rim.
    r,g,b=channels[:,:3].T.copy()
    weights=np.clip((b-r-.035)/.20,0,1)*np.clip((b-.14)/.24,0,1)
    weights*=np.clip((.92-r)/.33,0,1)
    weight=weights.reshape((-1,1))
    light=.21*r+.72*g+.07*b
    colour=light[:,None]*np.array([.60,.39,.27],dtype=np.float32)+np.array([.031,.015,.009],dtype=np.float32)
    sclera=(np.clip((light-.58)/.35,0,1) * np.clip((.15-np.abs(b-r))/.15,0,1))[:,None]
    neutral=channels[:,:3]*(1-.095*sclera)
    channels[:,:3]=neutral*(1-weight)+colour*weight
    image.pixels.foreach_set(rgba)
    image.update()


def soften_hair_tone(image):
    """Tint the donor color map without removing the sculpted gloss or tone gradients."""
    rgba = np.empty(len(image.pixels), dtype=np.float32)
    image.pixels.foreach_get(rgba)
    color = rgba.reshape((-1, 4))[:, :3]
    color *= np.array([.40, .30, .24], dtype=np.float32)
    image.pixels.foreach_set(rgba)
    image.update()
