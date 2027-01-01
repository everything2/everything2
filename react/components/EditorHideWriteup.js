import React from 'react'

import './EditorHideWriteup.css'
import { FaEye,FaEyeSlash } from "react-icons/fa"
import { IconContext } from "react-icons"
import { pressable } from '../utils/pressable'

// onPress(entry) is asked to hide or show it: useHideWriteup's ask
const EditorHideWriteup = ({entry,onPress}) => {
  const label = entry.notnew ? 'Show in New Writeups' : 'Hide from New Writeups'
  return <IconContext.Provider value={{style: { lineHeight: "inherit!important", verticalAlign: "middle" }}}>
      &nbsp;<span className="editorhidelink" aria-label={label} title={label} {...pressable(() => onPress(entry))}>{(entry.notnew)?(<>{'('}<FaEyeSlash />{')'}</>):(<>{'('}<FaEye />{')'}</>)}</span></IconContext.Provider>
}

export default EditorHideWriteup
